//
//  TaskManager.swift
//  Stack
//
//  Manages the stack of tasks
//

import Foundation
import Observation

private struct TaskStore: Codable {
    var activeTask: StackTask?
    var upNextTasks: [StackTask]
    var history: [String: [StackTask]]
}

@Observable
@MainActor
final class TaskManager {
    var storageURL: URL?
    var transientErrorMessage: String?
    var currentTask: StackTask?
    var upNextTasks: [StackTask] = []
    var history: [String: [StackTask]] = [:]

    @ObservationIgnored private let fileManager = FileManager.default
    @ObservationIgnored private let encoder = TaskManager.makeEncoder()
    @ObservationIgnored private let decoder = TaskManager.makeDecoder()
    @ObservationIgnored private let calendar = Calendar.current

    var inProgressTasks: [StackTask] {
        if let currentTask {
            return [currentTask] + upNextTasks
        }
        return upNextTasks
    }

    var completedTasks: [StackTask] {
        historyKeysDescending.flatMap { history[$0] ?? [] }
    }

    var isCurrentTaskRunning: Bool {
        currentTask?.startedAt != nil
    }

    private var historyKeysDescending: [String] {
        history.keys.sorted(by: >)
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }

    func configurePersistence(fileURL: URL) {
        storageURL = fileURL
        fetchTasks()
    }

    func dismissTransientError() {
        transientErrorMessage = nil
    }

    func fetchTasks(persistRepairs: Bool = true) {
        guard let storageURL else { return }

        if !fileManager.fileExists(atPath: storageURL.path) {
            currentTask = nil
            upNextTasks = []
            history = [:]
            transientErrorMessage = nil
            updateStatusButton()
            return
        }

        do {
            let data = try Data(contentsOf: storageURL)
            let store = try decoder.decode(TaskStore.self, from: data)

            currentTask = store.activeTask
            upNextTasks = store.upNextTasks
            history = store.history

            let repairedState = repairTaskState()
            transientErrorMessage = nil

            if repairedState && persistRepairs {
                _ = saveContext(refreshAfterSuccess: false, reloadAfterFailure: true)
                return
            }

            updateStatusButton()
        } catch let decodingError as DecodingError {
            print("Failed to decode tasks: \(decodingError)")
            replaceUnrecognizedStore(at: storageURL)
        } catch {
            print("Failed to load tasks: \(error)")
            transientErrorMessage = "\(String(localized: "error.loadFailed")) \(error.localizedDescription)"
            currentTask = nil
            upNextTasks = []
            history = [:]
            updateStatusButton()
        }
    }

    func addTask(title: String, makeActive: Bool = false) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let newTask = StackTask(title: trimmedTitle)

        if currentTask == nil || makeActive {
            if let currentTask {
                currentTask.stopTimer()
                upNextTasks.insert(currentTask, at: 0)
            }

            currentTask = newTask
            newTask.startTimer()
        } else {
            upNextTasks.insert(newTask, at: 0)
        }

        saveAndRefresh()
    }

    func removeCurrentTask() {
        guard currentTask != nil else { return }
        removeInProgressTask(at: 0)
    }

    func toggleCurrentTaskCompletion() {
        guard let currentTask else { return }
        completeTask(currentTask)
    }

    func completeTask(_ task: StackTask) {
        if task.id == currentTask?.id {
            currentTask?.stopTimer()
            currentTask = nil

            if !upNextTasks.isEmpty {
                currentTask = upNextTasks.removeFirst()
                currentTask?.startTimer()
            }
        } else if let index = upNextTasks.firstIndex(where: { $0.id == task.id }) {
            upNextTasks.remove(at: index)
        } else {
            return
        }

        task.startedAt = nil
        insertIntoHistory(task, on: Date())
        saveAndRefresh()
    }

    func uncompleteTask(_ task: StackTask) {
        guard removeFromHistory(taskID: task.id) != nil else { return }

        if let currentTask {
            currentTask.stopTimer()
            upNextTasks.insert(currentTask, at: 0)
        }

        currentTask = task
        task.startTimer()
        saveAndRefresh()
    }

    func toggleCurrentTaskTimer() {
        guard let currentTask else { return }

        if currentTask.startedAt != nil {
            currentTask.stopTimer()
        } else {
            currentTask.startTimer()
        }

        saveAndRefresh()
    }

    func stopCurrentTaskTimer() {
        guard let currentTask, currentTask.startedAt != nil else { return }

        currentTask.stopTimer()
        saveAndRefresh()
    }

    func makeTaskActive(_ task: StackTask) {
        guard let index = upNextTasks.firstIndex(where: { $0.id == task.id }) else { return }

        currentTask?.stopTimer()

        let newCurrentTask = upNextTasks.remove(at: index)
        if let currentTask {
            upNextTasks.insert(currentTask, at: 0)
        }

        currentTask = newCurrentTask
        newCurrentTask.startTimer()
        saveAndRefresh()
    }

    func makeInProgressTaskActive(at index: Int) {
        guard index > 0 && index < inProgressTasks.count else { return }
        makeTaskActive(inProgressTasks[index])
    }

    func renameTask(_ task: StackTask, to newTitle: String) {
        let trimmedTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        task.title = trimmedTitle
        saveAndRefresh()
    }

    func removeTask(_ task: StackTask) {
        if task.id == currentTask?.id,
           currentTask != nil {
            removeInProgressTask(at: 0)
            return
        }

        if let index = upNextTasks.firstIndex(where: { $0.id == task.id }) {
            removeInProgressTask(at: index + 1)
            return
        }

        if let location = historyLocation(forTaskID: task.id) {
            removeCompletedTask(at: flattenedCompletedIndex(for: location))
        }
    }

    func toggleInProgressTaskCompletion(at index: Int) {
        guard index >= 0 && index < inProgressTasks.count else { return }
        completeTask(inProgressTasks[index])
    }

    func toggleCompletedTaskCompletion(at index: Int) {
        guard let location = historyLocation(forCompletedIndex: index) else { return }
        let task = history[location.dayKey]![location.taskIndex]
        uncompleteTask(task)
    }

    func moveInProgressTaskUp(at index: Int) {
        guard index > 0 && index < inProgressTasks.count else { return }
        moveInProgressTask(from: index, to: index - 1)
    }

    func moveInProgressTaskDown(at index: Int) {
        guard index >= 0 && index < inProgressTasks.count - 1 else { return }
        moveInProgressTask(from: index, to: index + 1)
    }

    func moveInProgressTask(from sourceIndex: Int, to destinationIndex: Int) {
        guard sourceIndex != destinationIndex,
              sourceIndex >= 0 && sourceIndex < inProgressTasks.count,
              destinationIndex >= 0 && destinationIndex < inProgressTasks.count else { return }

        currentTask?.stopTimer()

        var tasks = inProgressTasks
        let movedTask = tasks.remove(at: sourceIndex)
        tasks.insert(movedTask, at: destinationIndex)

        currentTask = tasks.first
        upNextTasks = Array(tasks.dropFirst())
        currentTask?.startTimer()

        saveAndRefresh()
    }

    func removeInProgressTask(at index: Int) {
        guard index >= 0 && index < inProgressTasks.count else { return }

        var tasks = inProgressTasks
        let removedTask = tasks.remove(at: index)
        removedTask.stopTimer()

        currentTask = tasks.first
        upNextTasks = Array(tasks.dropFirst())
        currentTask?.startTimer()

        saveAndRefresh()
    }

    func removeCompletedTask(at index: Int) {
        guard let location = historyLocation(forCompletedIndex: index) else { return }

        history[location.dayKey]?.remove(at: location.taskIndex)
        if history[location.dayKey]?.isEmpty == true {
            history.removeValue(forKey: location.dayKey)
        }
        saveAndRefresh()
    }

    func removeAllInProgressTasks() {
        guard currentTask != nil || !upNextTasks.isEmpty else { return }

        currentTask?.stopTimer()
        currentTask = nil
        upNextTasks = []
        saveAndRefresh()
    }

    func removeAllCompletedTasks() {
        guard !history.isEmpty else { return }

        history = [:]
        saveAndRefresh()
    }

    func prepareForTermination() {
        var changedTasks = false

        if let currentTask, currentTask.startedAt != nil {
            currentTask.stopTimer()
            changedTasks = true
        }

        for task in upNextTasks where task.startedAt != nil {
            task.startedAt = nil
            changedTasks = true
        }

        for tasks in history.values {
            for task in tasks where task.startedAt != nil {
                task.startedAt = nil
                changedTasks = true
            }
        }

        if changedTasks {
            _ = saveContext(refreshAfterSuccess: false, reloadAfterFailure: false)
        }
    }

    private func replaceUnrecognizedStore(at url: URL) {
        do {
            let backupURL = url.deletingPathExtension().appendingPathExtension("bak.json")

            if fileManager.fileExists(atPath: backupURL.path) {
                try fileManager.removeItem(at: backupURL)
            }

            try fileManager.moveItem(at: url, to: backupURL)
            transientErrorMessage = nil
            currentTask = nil
            upNextTasks = []
            history = [:]
            _ = saveContext(refreshAfterSuccess: false, reloadAfterFailure: false)
        } catch {
            transientErrorMessage = "\(String(localized: "error.loadFailed")) \(error.localizedDescription)"
            currentTask = nil
            upNextTasks = []
            history = [:]
            updateStatusButton()
        }
    }

    private func repairTaskState() -> Bool {
        var repairedState = false

        if currentTask == nil, !upNextTasks.isEmpty {
            currentTask = upNextTasks.removeFirst()
            repairedState = true
        }

        for task in upNextTasks where task.startedAt != nil {
            task.startedAt = nil
            repairedState = true
        }

        for dayKey in history.keys.sorted() {
            let tasks = history[dayKey] ?? []
            var dayChanged = false

            for task in tasks where task.startedAt != nil {
                task.startedAt = nil
                dayChanged = true
            }

            if tasks.isEmpty {
                history.removeValue(forKey: dayKey)
                repairedState = true
            } else if dayChanged {
                history[dayKey] = tasks
                repairedState = true
            }
        }

        return repairedState
    }

    private func insertIntoHistory(_ task: StackTask, on date: Date) {
        let dayKey = historyDayKey(for: date)
        var tasks = history[dayKey] ?? []
        tasks.insert(task, at: 0)
        history[dayKey] = tasks
    }

    @discardableResult
    private func removeFromHistory(taskID: UUID) -> StackTask? {
        guard let location = historyLocation(forTaskID: taskID),
              var tasks = history[location.dayKey] else { return nil }

        let task = tasks.remove(at: location.taskIndex)
        if tasks.isEmpty {
            history.removeValue(forKey: location.dayKey)
        } else {
            history[location.dayKey] = tasks
        }
        return task
    }

    private func historyDayKey(for date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    private func historyLocation(forTaskID taskID: UUID) -> (dayKey: String, taskIndex: Int)? {
        for dayKey in historyKeysDescending {
            if let index = history[dayKey]?.firstIndex(where: { $0.id == taskID }) {
                return (dayKey, index)
            }
        }
        return nil
    }

    private func historyLocation(forCompletedIndex completedIndex: Int) -> (dayKey: String, taskIndex: Int)? {
        guard completedIndex >= 0 else { return nil }

        var offset = completedIndex
        for dayKey in historyKeysDescending {
            let taskCount = history[dayKey]?.count ?? 0
            if offset < taskCount {
                return (dayKey, offset)
            }
            offset -= taskCount
        }
        return nil
    }

    private func flattenedCompletedIndex(for location: (dayKey: String, taskIndex: Int)) -> Int {
        var index = 0
        for dayKey in historyKeysDescending {
            if dayKey == location.dayKey {
                return index + location.taskIndex
            }
            index += history[dayKey]?.count ?? 0
        }
        return index
    }

    private func saveAndRefresh() {
        _ = saveContext(refreshAfterSuccess: true, reloadAfterFailure: true)
    }

    @discardableResult
    private func saveContext(refreshAfterSuccess: Bool, reloadAfterFailure: Bool) -> Bool {
        guard let storageURL else { return false }

        do {
            let store = TaskStore(
                activeTask: currentTask,
                upNextTasks: upNextTasks,
                history: history
            )
            let data = try encoder.encode(store)
            try data.write(to: storageURL, options: [.atomic])
            transientErrorMessage = nil

            if refreshAfterSuccess {
                fetchTasks()
            } else {
                updateStatusButton()
            }

            return true
        } catch {
            print("Failed to save tasks: \(error)")
            transientErrorMessage = "\(String(localized: "error.saveFailed")) \(error.localizedDescription)"

            if reloadAfterFailure {
                fetchTasks(persistRepairs: false)
            } else {
                updateStatusButton()
            }

            return false
        }
    }

    private func updateStatusButton() {
        StatusItemController.shared.updateButton(
            title: currentTask?.title,
            isRunning: isCurrentTaskRunning
        )
    }
}
