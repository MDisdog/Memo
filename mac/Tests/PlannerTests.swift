import AppKit
import Foundation

@main
@MainActor
struct PlannerTests {
    static func main() async {
        var passed = 0
        var failed = 0

        func check(_ condition: Bool, _ name: String) {
            if condition {
                passed += 1
                print("ok   \(name)")
            } else {
                failed += 1
                print("FAIL \(name)")
            }
        }

        func temporaryStore() -> PlannerStore {
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("MemoTests-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return PlannerStore(storageURL: folder.appendingPathComponent("Planner.json"), notifications: nil)
        }

        // MARK: Legacy planner files still load and gain the new defaults.

        let legacy = """
        {
          "entries" : [
            {
              "id" : "B52EEF91-F7E5-48B3-8B92-A0E29B6CBF12",
              "title" : "Math quadratics PPQ",
              "kind" : "task",
              "subject" : "Mathematics",
              "date" : "2026-12-02",
              "time" : "14:30",
              "minutes" : 0,
              "priority" : "Normal",
              "notes" : "",
              "done" : false,
              "sample" : false,
              "tags" : ["Homework"]
            },
            {
              "id" : "1E28378D-E89F-4DCF-8915-8A05106934F2",
              "title" : "Computer science topic 8 SA",
              "kind" : "exam",
              "subject" : "Computer Science",
              "date" : "2026-12-01",
              "time" : "",
              "minutes" : 0,
              "priority" : "Normal",
              "notes" : "",
              "done" : false,
              "sample" : false
            }
          ]
        }
        """

        let store = temporaryStore()
        do {
            try Data(legacy.utf8).write(to: store.storageURL)
        } catch {
            print("FAIL could not write legacy fixture: \(error)")
            exit(1)
        }
        let loaded = PlannerStore(storageURL: store.storageURL, notifications: nil)
        check(loaded.message == nil, "legacy 1.4 planner file loads without an error")
        check(loaded.entries.count == 2, "legacy entries are preserved")
        let legacyTask = loaded.entries.first { $0.kind == .task }
        check(legacyTask?.reminder == nil, "legacy tasks default to no reminder")
        check(legacyTask?.actualMinutes == 0, "legacy entries default actual minutes to zero")
        check(legacyTask?.examID == nil, "legacy entries default to no linked exam")
        check(legacyTask?.parentID == nil, "legacy entries default to no attached parent")
        let legacyExam = loaded.entries.first { $0.kind == .exam }
        check(legacyExam?.activeTags.isEmpty == true, "legacy exams start without tags")

        // MARK: Reminder timing.

        var exam = Entry(title: "Data structures SA", kind: .exam, subject: "Computer Science",
                         date: "2026-12-03", time: "09:30", tags: ["Summative"],
                         reminder: Reminder(mode: .dayBefore))
        check(exam.activeTags == ["Summative"], "exams can carry a Summative tag")
        check(exam.effectivePriority == .high, "a Summative exam is high priority")
        let dayBefore = DateText.combine(day: DateText.parseDay("2026-12-02")!,
                                         time: DateText.parseTime("09:30")!)
        check(exam.reminderDate == dayBefore, "day-before reminder lands the previous day at the due time")

        exam.reminder = Reminder(mode: .atDueTime)
        check(exam.reminderDate.map(DateText.day) == "2026-12-03", "at-due reminder stays on the due date")
        check(exam.reminderDate.map(DateText.time) == "09:30", "at-due reminder keeps the due time")

        exam.reminder = Reminder(mode: .custom, customDate: "2026-11-28", customTime: "18:00")
        check(exam.reminderDate.map(DateText.day) == "2026-11-28", "custom reminder uses its own date")
        check(exam.reminderDate.map(DateText.time) == "18:00", "custom reminder uses its own time")

        let undatedExam = Entry(title: "No date", kind: .exam, reminder: Reminder(mode: .dayBefore))
        check(undatedExam.reminderDate == nil, "an entry without a date schedules no reminder")

        let study = Entry(title: "Reading", kind: .study, date: "2026-12-03",
                          reminder: Reminder(mode: .dayBefore))
        check(study.reminderDate == nil, "study sessions do not schedule reminders")

        let timedTask = Entry(title: "Essay", kind: .task, date: "2026-12-03",
                              reminder: Reminder(mode: .dayBefore))
        check(timedTask.reminderDate.map(DateText.time) == "09:00",
              "a day-before reminder without a time defaults to 09:00")
        check(timedTask.reminderDate.map(DateText.day) == "2026-12-02",
              "a task can be reminded one day before")

        // MARK: Saving, linking reviews and reloading.

        check(loaded.save(exam, replacing: nil), "saving an exam with tags and a reminder succeeds")
        let review = Entry(title: "Review: Data structures", kind: .study, subject: "Computer Science",
                           date: "2026-12-01", minutes: 45, done: true,
                           examID: exam.id, actualMinutes: 30)
        check(loaded.save(review, replacing: nil), "saving a linked review succeeds")
        let undatedTask = Entry(title: "Email teacher", kind: .task)
        check(loaded.save(undatedTask, replacing: nil), "saving an undated task succeeds")

        let reloaded = PlannerStore(storageURL: store.storageURL, notifications: nil)
        check(reloaded.message == nil, "the upgraded planner file reloads cleanly")
        let storedExam = reloaded.entries.first { $0.id == exam.id }
        let storedReview = reloaded.entries.first { $0.id == review.id }
        check(storedExam?.activeTags == ["Summative"], "exam tags survive a save and reload")
        check(storedExam?.reminder?.mode == .custom, "reminder mode survives a save and reload")
        check(storedExam?.reminder?.customDate == "2026-11-28", "custom reminder date survives a save and reload")
        check(storedExam?.reminder?.customTime == "18:00", "custom reminder time survives a save and reload")
        check(storedReview?.examID == exam.id, "review links survive a save and reload")
        check(storedReview?.minutes == 45 && storedReview?.actualMinutes == 30,
              "planned and actual review minutes survive a save and reload")
        check(reloaded.reviewSummary(for: storedExam!).plannedMinutes == 45,
              "exam review summary totals planned minutes")
        check(reloaded.reviewSummary(for: storedExam!).actualMinutes == 30,
              "exam review summary totals actual minutes")
        check(reloaded.examTitle(for: storedReview!) == exam.title, "a review resolves its exam title")

        // MARK: Plan for today.

        reloaded.planForToday(undatedTask.id)
        check(reloaded.entries.first { $0.id == undatedTask.id }?.date == DateText.day(.now),
              "an undated task can be planned for today")

        // MARK: Deleting an exam unlinks reviews, and undo restores both.

        check(reloaded.delete(exam.id), "deleting an exam succeeds")
        check(!reloaded.entries.contains { $0.id == exam.id }, "the deleted exam is gone")
        check(reloaded.entries.first { $0.id == review.id }?.examID == nil,
              "deleting an exam keeps its reviews but unlinks them")
        check(reloaded.pendingUndo?.title == exam.title, "deleting shows an undo banner")
        check(reloaded.canUndo, "a deletion can be undone")
        reloaded.undo()
        check(reloaded.entries.contains { $0.id == exam.id }, "undo brings the deleted exam back")
        check(reloaded.entries.first { $0.id == review.id }?.examID == exam.id,
              "undo restores the review link")
        check(reloaded.pendingUndo == nil, "undo dismisses the banner")

        // MARK: Attached tasks can coexist with their parent and be undone.

        let attachmentStore = temporaryStore()
        let project = Entry(title: "Finish physics project", kind: .task, subject: "Physics")
        check(attachmentStore.save(project, replacing: nil), "saving a parent task succeeds")
        var draft = Entry(title: "First draft", kind: .task, subject: "Physics", date: "2026-12-11")
        draft.parentID = project.id
        check(attachmentStore.save(draft, replacing: nil), "saving an attached task succeeds")
        var outline = Entry(title: "Outline", kind: .task, subject: "Physics", date: "2026-12-05")
        outline.parentID = draft.id
        check(attachmentStore.save(outline, replacing: nil), "an attached task can have its own attached task")
        check(attachmentStore.parentTitle(for: draft) == project.title,
              "an attached task resolves its parent title")
        check(attachmentStore.attachedSummary(for: project) == "1 attached task · 0 done",
              "a parent reports its attached task count")
        check(!attachmentStore.parentCandidates(for: project).contains { $0.id == draft.id || $0.id == outline.id },
              "parent candidates exclude descendants to prevent cycles")
        check(attachmentStore.parentCandidates(for: draft).contains { $0.id == project.id },
              "a task can be attached to another task")

        let attachmentReloaded = PlannerStore(storageURL: attachmentStore.storageURL, notifications: nil)
        check(attachmentReloaded.entries.first { $0.id == draft.id }?.parentID == project.id,
              "attachment links survive a save and reload")
        attachmentReloaded.toggle(draft.id)
        check(attachmentReloaded.attachedSummary(for: attachmentReloaded.entries.first { $0.id == project.id }!)
              == "1 attached task · 1 done", "a parent reports completed attached tasks")

        check(attachmentReloaded.delete(project.id), "deleting a parent task succeeds")
        check(attachmentReloaded.entries.first { $0.id == draft.id }?.parentID == nil,
              "deleting a parent keeps the attached task but unlinks it")
        attachmentReloaded.undo()
        check(attachmentReloaded.entries.first { $0.id == draft.id }?.parentID == project.id,
              "undo restores an attachment link")

        // MARK: Automatic backups and restoring a version.

        let backupStore = temporaryStore()
        for index in 0..<35 {
            let task = Entry(title: "Task \(index)", kind: .task)
            _ = backupStore.save(task, replacing: nil)
        }
        let backups = PlannerStore.loadBackups(at: backupStore.backupsURL)
        check(backups.count == PlannerStore.backupLimit,
              "automatic backups are pruned to \(PlannerStore.backupLimit) (found \(backups.count))")
        check(backups.first?.createdAt ?? .distantPast > backups.last?.createdAt ?? .distantFuture,
              "backups are listed newest first")

        backupStore.presentVersions()
        check(backupStore.isShowingVersions, "presenting versions opens the restore sheet")
        if let older = backupStore.backupVersions.first(where: { $0.entryCount == 10 }) {
            backupStore.restore(older)
            check(backupStore.entries.count == 10, "restoring a version brings back its entries")
            check(backupStore.canUndo, "a restore can be undone")
            check(backupStore.message != nil, "a restore reports what happened")
        } else {
            check(false, "an older version with 10 entries exists")
        }


        // MARK: Custom tags and repeated entries.

        let tagStore = temporaryStore()
        let tagged = Entry(title: "Lab report", kind: .task, tags: ["Coursework", "Summative"])
        check(tagged.activeTags == ["Summative", "Coursework"],
              "built-in tags sort before custom tags")
        check(tagged.hasTag("coursework"), "tag matching ignores case")
        check(tagged.effectivePriority == .high, "a custom entry carrying Summative is high priority")
        check(tagStore.save(tagged, replacing: nil), "saving a custom tag succeeds")
        check(tagStore.customTags == ["Coursework"], "custom tags are collected from entries")
        check(tagStore.allTags == ["Summative", "Formative", "Homework", "Project", "Coursework"],
              "the tag catalogue lists built-ins before custom tags")
        let tagReloaded = PlannerStore(storageURL: tagStore.storageURL, notifications: nil)
        check(tagReloaded.entries.first { $0.id == tagged.id }?.activeTags == ["Summative", "Coursework"],
              "custom tags survive a save and reload")

        let badTagStore = temporaryStore()
        let badTagJSON = """
        {"entries" : [
          {"id":"T1","title":"Bad tags","kind":"task","notes":"","done":false,"sample":false,
           "tags":["Coursework","coursework"]}
        ]}
        """
        try? Data(badTagJSON.utf8).write(to: badTagStore.storageURL)
        let badTags = PlannerStore(storageURL: badTagStore.storageURL, notifications: nil)
        check(badTags.message != nil, "duplicate tags of different case are rejected")
        check(badTags.entries.isEmpty, "a file with duplicate tags is not loaded")

        let repeatStore = temporaryStore()
        let calendar = DateText.calendar
        let base = calendar.startOfDay(for: .now)
        let inThreeDays = calendar.date(byAdding: .day, value: 3, to: base)!
        let weekly = RepeatRule(unit: .week, interval: 1)
        check(weekly.summary == "Weekly" && weekly.sentence == "Repeats weekly", "weekly rules read clearly")
        check(RepeatRule(unit: .week, interval: 2).summary == "Every 2 weeks",
              "custom intervals read clearly")
        check(weekly.nextDate(after: inThreeDays).map(DateText.day)
              == calendar.date(byAdding: .day, value: 10, to: base).map(DateText.day),
              "a weekly rule lands one week later")
        let overdue = calendar.date(byAdding: .day, value: -3, to: base)!
        check(weekly.nextDate(after: overdue).map(DateText.day)
              == calendar.date(byAdding: .day, value: 4, to: base).map(DateText.day),
              "a past occurrence rolls forward to the next future one")
        let jan31 = DateText.parseDay("2027-01-31")!
        check(RepeatRule(unit: .month, interval: 1).nextDate(after: jan31).map(DateText.day) == "2027-02-28",
              "monthly rules clamp to the last day of short months")

        let chore = Entry(title: "Read 20 pages", kind: .task, date: DateText.day(inThreeDays),
                          repeatRule: weekly)
        check(repeatStore.save(chore, replacing: nil), "saving a repeating task succeeds")
        repeatStore.toggle(chore.id)
        check(repeatStore.entries.count == 2, "completing a repeating task adds the next occurrence")
        let finished = repeatStore.entries.first { $0.done }
        let upcoming = repeatStore.entries.first { !$0.done }
        check(finished?.id == chore.id, "the original occurrence is marked complete")
        check(finished?.repeatRule == nil, "the completed occurrence stops repeating")
        check(upcoming?.date == DateText.day(calendar.date(byAdding: .day, value: 10, to: base)!),
              "the next occurrence gets the following date")
        check(upcoming?.repeatRule == weekly, "the next occurrence keeps the rule")
        repeatStore.undo()
        check(repeatStore.entries.count == 1, "undoing a repeat completion removes the new occurrence")
        check(repeatStore.entries.first?.done == false, "undo reopens the original occurrence")
        repeatStore.toggle(chore.id)
        let repeatReloaded = PlannerStore(storageURL: repeatStore.storageURL, notifications: nil)
        check(repeatReloaded.entries.count == 2, "repeating entries survive a save and reload")
        check(repeatReloaded.entries.first { !$0.done }?.repeatRule == weekly,
              "repeat rules survive a save and reload")

        let undatedRepeatStore = temporaryStore()
        let undatedRepeatJSON = """
        {"entries" : [
          {"id":"R1","title":"No date repeat","kind":"task","date":"","notes":"","done":false,
           "sample":false,"repeatRule":{"unit":"week","interval":1}}
        ]}
        """
        try? Data(undatedRepeatJSON.utf8).write(to: undatedRepeatStore.storageURL)
        let undatedRepeat = PlannerStore(storageURL: undatedRepeatStore.storageURL, notifications: nil)
        check(undatedRepeat.message != nil, "a repeating entry without a date is rejected")

        // MARK: Desktop Bubbles — pinning, colors, settings, sizing, physics & SPU tilt (1.9).

        let bubbleStore = temporaryStore()
        let bubbleTask = Entry(title: "Pinned revision", kind: .task, subject: "Biology",
                               date: DateText.day(.now))
        check(bubbleStore.save(bubbleTask, replacing: nil), "saving a bubble candidate succeeds")
        check(bubbleStore.pinnedEntries.isEmpty, "entries start unpinned")
        check(bubbleStore.entries.first { $0.id == bubbleTask.id }?.pinnedToDesktop == nil,
              "a new entry stores no pin flag")

        bubbleStore.togglePin(bubbleTask.id)
        check(bubbleStore.entries.first { $0.id == bubbleTask.id }?.pinnedToDesktop == true,
              "togglePin pins an entry to the desktop")
        check(bubbleStore.pinnedEntries.map(\.id) == [bubbleTask.id],
              "a pinned entry appears in pinnedEntries")
        check(bubbleStore.undoLabel == "Pin “Pinned revision”", "pinning records an undo label")

        bubbleStore.togglePin(bubbleTask.id)
        check(bubbleStore.entries.first { $0.id == bubbleTask.id }?.pinnedToDesktop == nil,
              "togglePin unpins an entry")
        check(bubbleStore.pinnedEntries.isEmpty, "an unpinned entry leaves pinnedEntries")

        bubbleStore.togglePin(bubbleTask.id)
        check(bubbleStore.undoLabel == "Pin “Pinned revision”", "re-pinning records an undo label again")
        bubbleStore.undo()
        check(bubbleStore.entries.first { $0.id == bubbleTask.id }?.pinnedToDesktop == nil,
              "undo removes the pin")
        bubbleStore.undo()
        check(bubbleStore.entries.first { $0.id == bubbleTask.id }?.pinnedToDesktop == true,
              "undo restores the pin")

        // Completing or deleting a pinned entry removes its bubble, and undo restores it.
        bubbleStore.toggle(bubbleTask.id)
        check(bubbleStore.pinnedEntries.isEmpty, "completing a pinned entry removes its bubble")
        bubbleStore.undo()
        check(bubbleStore.pinnedEntries.map(\.id) == [bubbleTask.id],
              "undoing a completion brings the bubble back")

        check(bubbleStore.delete(bubbleTask.id), "deleting a pinned entry succeeds")
        check(bubbleStore.pinnedEntries.isEmpty, "deleting a pinned entry removes its bubble")
        bubbleStore.undo()
        check(bubbleStore.pinnedEntries.map(\.id) == [bubbleTask.id],
              "undoing a deletion restores the pinned bubble")

        // Color overrides and hex validation.
        check(bubbleStore.entries.first { $0.id == bubbleTask.id }?.bubbleColorHex == nil,
              "a new entry has no bubble color override")
        bubbleStore.setBubbleColor(bubbleTask.id, hex: "007aff")
        check(bubbleStore.entries.first { $0.id == bubbleTask.id }?.bubbleColorHex == "#007AFF",
              "a bubble color is normalized to #RRGGBB")
        check(bubbleStore.undoLabel == "Change bubble colour of “Pinned revision”",
              "changing a bubble color records an undo label")
        bubbleStore.setBubbleColor(bubbleTask.id, hex: "not-hex")
        check(bubbleStore.entries.first { $0.id == bubbleTask.id }?.bubbleColorHex == "#007AFF",
              "an invalid bubble color is ignored rather than stored")
        bubbleStore.undo()
        check(bubbleStore.entries.first { $0.id == bubbleTask.id }?.bubbleColorHex == nil,
              "undo clears a bubble color override")

        let bubbleReloaded = PlannerStore(storageURL: bubbleStore.storageURL, notifications: nil)
        check(bubbleReloaded.message == nil, "a planner file with bubble fields reloads cleanly")
        check(bubbleReloaded.entries.first { $0.id == bubbleTask.id }?.pinnedToDesktop == true,
              "pin state survives a save and reload")

        check(BubbleColor.normalize("#4A90E2") == "#4A90E2", "hex colors with a hash normalize")
        check(BubbleColor.normalize("4a90e2") == "#4A90E2", "hex colors without a hash normalize")
        check(BubbleColor.normalize("#4A90E") == nil, "five-digit hex colors are rejected")
        check(BubbleColor.normalize("#GGGGGG") == nil, "non-hex characters are rejected")
        check(BubbleColor.normalize("") == nil, "an empty color is rejected")
        check(BubbleColor.normalize(nil) == nil, "a nil color stays nil")
        check(BubbleColor.isValidStored(nil), "a missing bubble color is valid")
        check(!BubbleColor.isValidStored("blue"), "a color name is not a valid stored color")
        check(BubbleColor.hex(from: BubbleColor.color("#30D158")) == "#30D158",
              "Color to hex round-trips cleanly in sRGB")

        // Legacy and invalid planner files with the new fields.
        let bubbleLegacyStore = temporaryStore()
        let legacyBubbleJSON = """
        {"entries" : [
          {"id":"L1","title":"Legacy task","kind":"task","date":"","notes":"","done":false,
           "sample":false}
        ]}
        """
        try? Data(legacyBubbleJSON.utf8).write(to: bubbleLegacyStore.storageURL)
        let legacyBubble = PlannerStore(storageURL: bubbleLegacyStore.storageURL, notifications: nil)
        check(legacyBubble.message == nil, "a 1.8 planner file without bubble fields still loads")
        check(legacyBubble.entries.first?.pinnedToDesktop == nil, "legacy entries default to unpinned")
        check(legacyBubble.entries.first?.bubbleColorHex == nil, "legacy entries default to no bubble color")

        let badColorStore = temporaryStore()
        let badColorJSON = """
        {"entries" : [
          {"id":"C1","title":"Bad color","kind":"task","date":"","notes":"","done":false,
           "sample":false,"bubbleColorHex":"#12345"}
        ]}
        """
        try? Data(badColorJSON.utf8).write(to: badColorStore.storageURL)
        let badColor = PlannerStore(storageURL: badColorStore.storageURL, notifications: nil)
        check(badColor.message != nil, "an invalid stored bubble color marks the file as corrupt")
        check(badColor.entries.isEmpty, "a file with an invalid bubble color is not loaded")

        // Settings defaults, flat weightless default, clamping, and persistence.
        let defaults = BubbleSettings()
        check(defaults.bubblesEnabled && defaults.edgeCohesionEnabled && defaults.deadlineGrowthEnabled
              && defaults.highPriorityLargerEnabled && defaults.physicsEnabled && defaults.gravityEnabled,
              "every core bubble behavior toggle defaults to true")
        check(defaults.floatAboveWindows == false, "bubbles sit on the desktop layer by default")
        check(defaults.defaultColorHex == "#FFFFFF", "the default bubble color is Liquid Clear")
        check(defaults.opacity == 0.20, "the default glass opacity is 0.20")
        check(BubbleColor.isClear("#ffffff"), "Liquid Clear detection normalizes case")
        check(defaults.baseDiameter == 104, "the default base diameter is 104 pt")
        check(defaults.virtualTiltVector == .zero && defaults.virtualTiltStrength == 0,
              "the default virtual tilt is flat (0°, weightless)")
        check(defaults.virtualTiltAngleDegrees == nil, "a flat virtual tilt reports nil angle")

        var clamped = BubbleSettings()
        clamped.opacity = 4.0
        clamped.baseDiameter = 12.0
        clamped.virtualTiltX = 3.0
        clamped.virtualTiltY = 4.0
        clamped.defaultColorHex = "invalid"
        let fixed = clamped.clamped
        check(fixed.opacity == 0.95, "opacity clamps to its upper bound")
        check(fixed.baseDiameter == 72, "base diameter clamps to its lower bound")
        check(abs(hypot(fixed.virtualTiltX, fixed.virtualTiltY) - 1.0) < 0.0001,
              "2D virtual tilt clamps cleanly onto the unit circle")
        check(fixed.defaultColorHex == "#FFFFFF", "an invalid default color falls back safely")

        var polarTilt = BubbleSettings()
        polarTilt.setVirtualTiltPolar(angleDegrees: 270, strength: 0.5)
        check(abs(polarTilt.virtualTiltVector.dx) < 0.001 && abs(polarTilt.virtualTiltVector.dy + 0.5) < 0.001,
              "270° polar tilt points straight down with the requested strength")
        check(abs((polarTilt.virtualTiltAngleDegrees ?? 0) - 270) < 0.01,
              "virtualTiltAngleDegrees reports 270° for downward tilt")

        let settingsFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("MemoBubbleSettings-\(UUID().uuidString)", isDirectory: true)
        let settingsURL = settingsFolder.appendingPathComponent("BubbleSettings.json")
        let settingsStore = BubbleSettingsStore(storageURL: settingsURL)
        check(settingsStore.settings == BubbleSettings.default, "a missing settings file loads the defaults")
        settingsStore.update {
            $0.bubblesEnabled = false
            $0.floatAboveWindows = true
        }
        check(settingsStore.settings.bubblesEnabled == false && settingsStore.settings.floatAboveWindows == true,
              "settings updates publish immediately")
        let reloadedSettings = BubbleSettingsStore(storageURL: settingsURL)
        check(reloadedSettings.settings.bubblesEnabled == false && reloadedSettings.settings.floatAboveWindows == true,
              "settings survive a save and reload")
        check(reloadedSettings.settings.physicsEnabled, "unset settings keep their defaults on reload")
        settingsStore.setDefaultColor("ff9f0a")
        check(settingsStore.settings.defaultColorHex == "#FF9F0A", "the default color can be changed")
        settingsStore.update { $0.opacity = -2 }
        check(settingsStore.settings.opacity == 0.05, "settings edits clamp before storage")
        settingsStore.reset()
        check(settingsStore.settings == BubbleSettings.default, "resetting restores every default")
        let partialURL = settingsFolder.appendingPathComponent("Partial.json")
        try? Data(#"{"opacity": 0.55, "virtualTiltAngleDegrees": 270, "virtualTiltStrength": 0.35}"#.utf8)
            .write(to: partialURL)
        let partial = BubbleSettingsStore(storageURL: partialURL)
        check(partial.settings.opacity == 0.55, "a partial settings file keeps its stored value")
        check(partial.settings.gravityEnabled && partial.settings.virtualTiltVector == .zero,
              "legacy settings files upgrade cleanly to flat 0° default tilt")

        // Deadline growth & priority sizing curve.
        let sizingBase = Entry(title: "Sizing", kind: .task, subject: "Physics")
        func sized(_ entry: Entry, settings: BubbleSettings = BubbleSettings(), now: Date = .now) -> CGFloat {
            BubbleSizing.diameter(for: entry, settings: settings, now: now)
        }
        let today = DateText.calendar.startOfDay(for: .now)
        let now = Date()
        let baseD = BubbleSettings.default.baseDiameter // 104
        var farFuture = sizingBase
        farFuture.date = DateText.day(DateText.calendar.date(byAdding: .day, value: 30, to: today)!)
        check(sized(farFuture, now: now) == CGFloat(baseD), "a bubble due in a month keeps its base size")

        var halfWindowEntry = sizingBase
        let threeDayFactor = BubbleSizing.deadlineFactor(daysRemaining: 3.5)
        check(abs(threeDayFactor - 1.19) < 0.001,
              "3.5 days out sits halfway up the growth curve (got \(threeDayFactor))")
        halfWindowEntry.date = DateText.day(DateText.calendar.date(byAdding: .day, value: 3, to: today)!)
        check(sized(halfWindowEntry, now: now) > CGFloat(baseD),
              "a bubble due in 3 days grows larger than base size")

        var dueToday = sizingBase
        dueToday.date = DateText.day(today)
        check(abs(sized(dueToday, now: now) - CGFloat(baseD * 1.42)) < 0.05,
              "a bubble due today uses the 1.42× due-today factor")

        var overdueSizing = sizingBase
        overdueSizing.date = DateText.day(DateText.calendar.date(byAdding: .day, value: -4, to: today)!)
        check(sized(overdueSizing, now: now) > sized(dueToday, now: now),
              "a multi-day overdue bubble grows slightly larger than due-today")
        check(abs(sized(overdueSizing, now: now) - CGFloat(baseD * 1.46)) < 0.05,
              "4 days overdue scales smoothly to 1.46×")

        check(BubbleSizing.deadlineFactor(daysRemaining: 7) == 1.00, "seven days out has factor 1.00")
        check(BubbleSizing.deadlineFactor(daysRemaining: -20) == 1.48, "overdue growth caps cleanly at 1.48×")

        var growthOff = BubbleSettings()
        growthOff.deadlineGrowthEnabled = false
        check(sized(dueToday, settings: growthOff, now: now) == CGFloat(baseD),
              "turning deadline growth off restores the base size")

        // High priority scaling.
        var highPriority = sizingBase
        highPriority.date = ""
        highPriority.priority = .high
        check(abs(sized(highPriority, now: now) - CGFloat(baseD * 1.22)) < 0.05,
              "a high-priority bubble grows by 1.22×")
        var summativeExam = Entry(title: "Summative", kind: .exam, tags: ["Summative"])
        summativeExam.date = ""
        check(abs(sized(summativeExam, now: now) - CGFloat(baseD * 1.22)) < 0.05,
              "a Summative exam counts as high priority for bubble sizing")
        var priorityOff = BubbleSettings()
        priorityOff.highPriorityLargerEnabled = false
        check(sized(highPriority, settings: priorityOff, now: now) == CGFloat(baseD),
              "turning high-priority scaling off restores the base size")

        // Clamping and per-entry color overrides.
        var hugeSettings = BubbleSettings()
        hugeSettings.baseDiameter = 168
        var hugeEntry = highPriority
        hugeEntry.date = DateText.day(today)
        check(BubbleSizing.diameter(for: hugeEntry, settings: hugeSettings, now: now) == 230,
              "final diameter clamps at 230 pt")
        var tinySettings = BubbleSettings()
        tinySettings.baseDiameter = 72
        var tinyEntry = sizingBase
        tinyEntry.date = ""
        check(BubbleSizing.diameter(for: tinyEntry, settings: tinySettings, now: now) == 72,
              "final diameter honors a compact 72 pt base size")
        check(BubbleSizing.diameter(for: Entry(title: "x"), settings: BubbleSettings(), now: now) == CGFloat(baseD),
              "an undated normal-priority entry keeps the base size")

        var tinted = Entry(title: "Tinted", kind: .task)
        tinted.bubbleColorHex = "30d158"
        check(tinted.bubbleHex(fallback: "#5AC8FA") == "#30D158",
              "a per-bubble color overrides the global color")
        tinted.bubbleColorHex = nil
        check(tinted.bubbleHex(fallback: "#5AC8FA") == "#5AC8FA",
              "without an override the global color is used")

        // MARK: 2D Bubble Physics Engine.

        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        var flatSettings = BubbleSettings()
        flatSettings.gravityEnabled = false
        flatSettings.edgeCohesionEnabled = false
        let noGravity = CGVector.zero

        func bubble(_ id: String, x: CGFloat, y: CGFloat, radius: CGFloat = 40,
                    velocity: CGVector = .zero) -> BubbleBody {
            BubbleBody(id: id, position: CGPoint(x: x, y: y), velocity: velocity, radius: radius)
        }

        // Head-on elastic collision transfers momentum cleanly.
        var world = BubblePhysicsWorld(bodies: [
            bubble("a", x: 400, y: 400, velocity: CGVector(dx: 320, dy: 0)),
            bubble("b", x: 472, y: 400)
        ])
        world.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        let mover = world.body(id: "a")!
        let target = world.body(id: "b")!
        check(target.velocity.dx > 0, "a head-on collision accelerates the stationary bubble")
        check(target.velocity.dx > mover.velocity.dx,
              "the struck equal-mass bubble carries higher forward speed than the striker")
        check(mover.speed < 320, "the striking bubble loses speed on impact")
        check(abs(target.velocity.dy) < 0.001 && abs(mover.velocity.dy) < 0.001,
              "a head-on horizontal collision stays strictly horizontal")

        // Area-proportional mass (r²): heavy bubble transfers higher speed to light bubble.
        var massWorld = BubblePhysicsWorld(bodies: [
            bubble("heavy", x: 400, y: 400, radius: 70, velocity: CGVector(dx: 300, dy: 0)),
            bubble("light", x: 500, y: 400, radius: 35)
        ])
        massWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        check(massWorld.body(id: "light")!.velocity.dx > 300,
              "a heavier (r²) bubble launches a lighter bubble faster than its own approach speed")
        check(massWorld.body(id: "heavy")!.velocity.dx > 0,
              "a heavy bubble continues moving forward after striking a much lighter bubble")

        // Overlapping and coincident bubbles separate without NaN or velocity explosion.
        var overlapWorld = BubblePhysicsWorld(bodies: [
            bubble("x", x: 500, y: 400),
            bubble("y", x: 510, y: 400)
        ])
        for _ in 0..<60 {
            overlapWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        }
        let separatedX = overlapWorld.body(id: "x")!
        let separatedY = overlapWorld.body(id: "y")!
        let separation = hypot(separatedY.position.x - separatedX.position.x,
                               separatedY.position.y - separatedX.position.y)
        check(separation >= 79.5, "overlapping bubbles separate cleanly to >= r1 + r2 (got \(separation))")
        check(separatedX.position.x.isFinite && separatedY.position.x.isFinite,
              "separation never produces NaN positions")
        check(separatedX.speed < 3000 && separatedY.speed < 3000,
              "separation never explodes velocities")

        var coincidentWorld = BubblePhysicsWorld(bodies: [
            bubble("p", x: 600, y: 400),
            bubble("q", x: 600, y: 400)
        ])
        for _ in 0..<30 {
            coincidentWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        }
        let coincidentDistance = hypot(
            coincidentWorld.body(id: "q")!.position.x - coincidentWorld.body(id: "p")!.position.x,
            coincidentWorld.body(id: "q")!.position.y - coincidentWorld.body(id: "p")!.position.y
        )
        check(coincidentDistance >= 79.5, "coincident-center bubbles separate deterministically")

        // Active drag transfers momentum into neighbors and flicks on quick release.
        var dragWorld = BubblePhysicsWorld(bodies: [
            bubble("finger", x: 300, y: 400),
            bubble("victim", x: 420, y: 400)
        ])
        dragWorld.beginDrag(id: "finger", at: CGPoint(x: 300, y: 400), time: 0)
        dragWorld.drag(id: "finger", to: CGPoint(x: 340, y: 400), time: 0.016)
        dragWorld.drag(id: "finger", to: CGPoint(x: 385, y: 400), time: 0.033)
        dragWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        check(dragWorld.body(id: "victim")!.velocity.dx > 0,
              "dragging a bubble into a stationary neighbor knocks it away with momentum")
        check(dragWorld.body(id: "finger")!.position == CGPoint(x: 385, y: 400),
              "the dragged bubble stays locked to the cursor position")
        check(dragWorld.body(id: "finger")!.inverseMass == 0,
              "a dragged bubble acts with infinite effective mass")
        dragWorld.endDrag(id: "finger", time: 0.050)
        check(dragWorld.body(id: "finger")!.velocity.dx > 1500,
              "releasing mid-motion imparts a crisp flick velocity")
        check(dragWorld.body(id: "finger")!.isDragging == false,
              "ending a drag clears isDragging")

        // Pause-to-place: holding cursor stationary before releasing must NOT launch the bubble.
        var placeWorld = BubblePhysicsWorld(bodies: [bubble("careful", x: 200, y: 400)])
        placeWorld.beginDrag(id: "careful", at: CGPoint(x: 200, y: 400), time: 0.0)
        placeWorld.drag(id: "careful", to: CGPoint(x: 350, y: 400), time: 0.020)
        placeWorld.drag(id: "careful", to: CGPoint(x: 500, y: 400), time: 0.040)
        // User holds still for 200 ms before letting go:
        placeWorld.endDrag(id: "careful", time: 0.240)
        check(placeWorld.body(id: "careful")!.velocity == .zero,
              "pausing the cursor before releasing places the bubble without accidental fling")

        // Screen-boundary bounce.
        var wallWorld = BubblePhysicsWorld(bodies: [
            bubble("flyer", x: 1185, y: 400, velocity: CGVector(dx: 900, dy: 0))
        ])
        for _ in 0..<18 {
            wallWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        }
        let flyer = wallWorld.body(id: "flyer")!
        check(flyer.position.x <= 1200 - 40 + 0.001, "a bubble stays inside the right screen edge")
        check(flyer.velocity.dx < 0, "a fast bubble bounces back off the right screen edge")
        check(abs(flyer.velocity.dx) < 900, "screen-edge bounce dissipates energy")

        // Gravity & 2D Tilt vectors.
        var gravitySettings = BubbleSettings()
        gravitySettings.edgeCohesionEnabled = false
        var fallWorld = BubblePhysicsWorld(bodies: [bubble("faller", x: 600, y: 700)])
        for _ in 0..<12 {
            fallWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: gravitySettings,
                           gravity: CGVector(dx: 0, dy: -0.8))
        }
        let faller = fallWorld.body(id: "faller")!
        check(faller.velocity.dy < 0 && faller.position.y < 700,
              "downward gravity vector accelerates a bubble downward")

        var sideTiltWorld = BubblePhysicsWorld(bodies: [bubble("side", x: 600, y: 400)])
        for _ in 0..<12 {
            sideTiltWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: gravitySettings,
                               gravity: CGVector(dx: 0.7, dy: 0))
        }
        check(sideTiltWorld.body(id: "side")!.velocity.dx > 0
              && abs(sideTiltWorld.body(id: "side")!.velocity.dy) < 0.01,
              "a rightward tilt vector pulls bubbles cleanly to the right")

        var weightlessWorld = BubblePhysicsWorld(bodies: [bubble("float", x: 600, y: 500)])
        for _ in 0..<20 {
            weightlessWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: gravitySettings,
                                 gravity: BubbleSettings.default.virtualTiltVector)
        }
        check(weightlessWorld.body(id: "float")!.position == CGPoint(x: 600, y: 500),
              "at 0° flat tilt, bubbles stay weightlessly where placed")

        var gravityOff = gravitySettings
        gravityOff.gravityEnabled = false
        var gravityOffWorld = BubblePhysicsWorld(bodies: [bubble("still", x: 600, y: 700)])
        for _ in 0..<10 {
            gravityOffWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: gravityOff,
                                 gravity: CGVector(dx: 0, dy: -1))
        }
        check(gravityOffWorld.body(id: "still")!.velocity == .zero,
              "gravityEnabled == false disables gravity even under tilt")

        // Large frame spikes clamp cleanly.
        var spikeWorld = BubblePhysicsWorld(bodies: [
            bubble("s1", x: 400, y: 400, velocity: CGVector(dx: 400, dy: 0)),
            bubble("s2", x: 470, y: 400)
        ])
        spikeWorld.step(dt: 15.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        check(spikeWorld.body(id: "s1")!.position.x.isFinite && spikeWorld.body(id: "s2")!.position.x.isFinite,
              "huge dt spikes are clamped safely")

        // physicsEnabled == false freezes collisions, inertia, and gravity.
        var physicsOff = BubbleSettings()
        physicsOff.physicsEnabled = false
        physicsOff.edgeCohesionEnabled = false
        var offWorld = BubblePhysicsWorld(bodies: [
            bubble("still1", x: 500, y: 400, velocity: CGVector(dx: 500, dy: 0)),
            bubble("still2", x: 512, y: 400)
        ])
        for _ in 0..<20 {
            offWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: physicsOff,
                          gravity: CGVector(dx: 0, dy: -1))
        }
        check(offWorld.body(id: "still1")!.position == CGPoint(x: 500, y: 400)
              && offWorld.body(id: "still1")!.velocity == .zero,
              "physicsEnabled == false disables inertia, collisions, and gravity")

        // Edge cohesion, meniscus squish, and breakaway.
        var cohesionSettings = BubbleSettings()
        cohesionSettings.gravityEnabled = false
        var edgeWorld = BubblePhysicsWorld(bodies: [bubble("hugger", x: 1200 - 40 - 14, y: 400)])
        for _ in 0..<90 {
            edgeWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        }
        let hugger = edgeWorld.body(id: "hugger")!
        check(hugger.adheredEdge == .right, "a bubble within the cohesion band adheres to the right edge")
        check(abs(hugger.position.x - (1200 - 40)) < 0.5,
              "an adhered bubble settles flush against the edge")
        check(hugger.squish > 0.85, "an adhered bubble develops meniscus squish deformation")
        check(hugger.speed == 0, "an adhered bubble comes cleanly to rest")

        edgeWorld.beginDrag(id: "hugger", at: hugger.position, time: 0)
        edgeWorld.drag(id: "hugger", to: CGPoint(x: 1200 - 40 - 15, y: 400), time: 0.016)
        edgeWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        check(edgeWorld.body(id: "hugger")!.adheredEdge == .right
              && edgeWorld.body(id: "hugger")!.squish > 0.1,
              "pulling partway inside breakaway distance tapers meniscus squish smoothly")
        edgeWorld.drag(id: "hugger", to: CGPoint(x: 1200 - 40 - 55, y: 400), time: 0.032)
        edgeWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        check(edgeWorld.body(id: "hugger")!.adheredEdge == nil
              && edgeWorld.body(id: "hugger")!.squish == 0,
              "dragging past breakaway distance detaches cleanly with zero squish")

        var hitWorld = BubblePhysicsWorld(bodies: [
            BubbleBody(id: "attached", position: CGPoint(x: 1200 - 40, y: 400),
                       velocity: CGVector(dx: -360, dy: 0), radius: 40,
                       adheredEdge: .right, squish: 1.0)
        ])
        hitWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        check(hitWorld.body(id: "attached")!.adheredEdge == nil,
              "a strong inward collision breaks edge adhesion")

        // Idle detection — including stacked bubbles under active gravity with cohesion off!
        let quietWorld = BubblePhysicsWorld(bodies: [bubble("quiet", x: 600, y: 400)])
        check(quietWorld.isIdle(settings: flatSettings), "a stationary world is idle")

        var stackedWorld = BubblePhysicsWorld(bodies: [
            bubble("bottom", x: 600, y: 60),
            bubble("top", x: 600, y: 150)
        ])
        let downTilt = CGVector(dx: 0, dy: -0.6)
        for _ in 0..<240 {
            stackedWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: gravitySettings, gravity: downTilt)
        }
        check(stackedWorld.isIdle(settings: gravitySettings, gravity: downTilt),
              "stacked bubbles under active downward gravity settle and enter zero-CPU idle sleep")

        // Gentle tilt startup: a low incline (dy = -0.15) smoothly accelerates from rest without sticking.
        var gentleTiltWorld = BubblePhysicsWorld(bodies: [bubble("gentle", x: 600, y: 700)])
        for _ in 0..<60 {
            gentleTiltWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: gravitySettings,
                                 gravity: CGVector(dx: 0, dy: -0.15))
        }
        let gentleBody = gentleTiltWorld.body(id: "gentle")!
        check(700 - gentleBody.position.y > 20.0 && gentleBody.velocity.dy < -30.0,
              "a gentle tilt smoothly accelerates a bubble from rest without sticking")

        // Smooth tangential edge glide: an adhered bubble glides freely along the edge.
        var glideWorld = BubblePhysicsWorld(bodies: [
            BubbleBody(id: "glider", position: CGPoint(x: 1200 - 40, y: 300),
                       velocity: CGVector(dx: 0, dy: 240), radius: 40,
                       adheredEdge: .right, squish: 1.0)
        ])
        for _ in 0..<30 {
            glideWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        }
        let glider = glideWorld.body(id: "glider")!
        check(glider.position.y - 300 > 60.0 && glider.adheredEdge == .right,
              "an adhered bubble glides smoothly along the edge without feeling glued")

        // Multi-bubble edge cohesion never overlaps or jams adjacent adhered bubbles.
        var edgeClusterWorld = BubblePhysicsWorld(bodies: [
            bubble("e1", x: 1200 - 40 - 10, y: 400),
            bubble("e2", x: 1200 - 40 - 10, y: 430)
        ])
        for _ in 0..<45 {
            edgeClusterWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        }
        let e1 = edgeClusterWorld.body(id: "e1")!
        let e2 = edgeClusterWorld.body(id: "e2")!
        let edgePairDist = hypot(e2.position.x - e1.position.x, e2.position.y - e1.position.y)
        check(edgePairDist >= 79.5,
              "bubbles cohering to the same edge never overlap or jam (got \(edgePairDist))")

        // 3-bubble Newton's cradle chain collision propagates momentum cleanly to the end bubble.
        var cradleWorld = BubblePhysicsWorld(bodies: [
            bubble("c1", x: 300, y: 400, velocity: CGVector(dx: 420, dy: 0)),
            bubble("c2", x: 382, y: 400),
            bubble("c3", x: 463, y: 400)
        ])
        for _ in 0..<15 {
            cradleWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        }
        let c1 = cradleWorld.body(id: "c1")!
        let c2 = cradleWorld.body(id: "c2")!
        let c3 = cradleWorld.body(id: "c3")!
        check(c3.velocity.dx > 180 && hypot(c3.position.x - c2.position.x, c3.position.y - c2.position.y) >= 79.5
              && hypot(c2.position.x - c1.position.x, c2.position.y - c1.position.y) >= 79.5,
              "a 3-bubble Newton's cradle collision transfers momentum cleanly without overlap")

        // Swept fast drag anti-tunneling: a 180pt single-frame drag across a smaller bubble still knocks it away.
        var sweepWorld = BubblePhysicsWorld(bodies: [
            bubble("sweeper", x: 300, y: 400, radius: 40),
            bubble("smallTarget", x: 400, y: 400, radius: 30)
        ])
        sweepWorld.beginDrag(id: "sweeper", at: CGPoint(x: 300, y: 400), time: 0.0)
        sweepWorld.drag(id: "sweeper", to: CGPoint(x: 480, y: 400), time: 0.016)
        sweepWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        check(sweepWorld.body(id: "smallTarget")!.velocity.dx > 200,
              "swept kinematic drag prevents fast drags from tunneling past smaller bubbles")

        // Holding cursor stationary while still mouse-down decays pointerVelocity to zero.
        var holdDragWorld = BubblePhysicsWorld(bodies: [bubble("holder", x: 300, y: 400)])
        holdDragWorld.beginDrag(id: "holder", at: CGPoint(x: 300, y: 400), time: 0.0)
        holdDragWorld.drag(id: "holder", to: CGPoint(x: 420, y: 400), time: 0.016)
        for _ in 0..<20 {
            holdDragWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        }
        check(hypot(holdDragWorld.body(id: "holder")!.pointerVelocity.dx,
                    holdDragWorld.body(id: "holder")!.pointerVelocity.dy) < 1.0,
              "holding the cursor still during drag decays residual contact velocity to zero")

        // Energetic collision imparts impactSquish which relaxes cleanly back to zero.
        var impactWorld = BubblePhysicsWorld(bodies: [
            bubble("imp1", x: 400, y: 400, velocity: CGVector(dx: 500, dy: 0)),
            bubble("imp2", x: 470, y: 400)
        ])
        impactWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        let afterImpact = impactWorld.body(id: "imp2")!.impactSquish
        check(afterImpact > 0.05, "an energetic impact imparts directional liquid wobble")
        for _ in 0..<90 {
            impactWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        }
        check(impactWorld.body(id: "imp2")!.impactSquish == 0,
              "impact wobble decays cleanly to zero at rest")

        // Fast border rebound: hitting a screen edge with edgeCohesionEnabled bounces crisply
        // without getting trapped or staying compressed.
        var reboundWorld = BubblePhysicsWorld(bodies: [
            bubble("rebounder", x: 1200 - 40 - 4, y: 400, velocity: CGVector(dx: 220, dy: 0))
        ])
        for _ in 0..<4 {
            reboundWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        }
        let bounced = reboundWorld.body(id: "rebounder")!
        check(bounced.velocity.dx < -100 && bounced.adheredEdge == nil && bounced.squish == 0,
              "hitting a border rebounds crisply instead of sticking compressed (vx=\(bounced.velocity.dx))")
        for _ in 0..<15 {
            reboundWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        }
        check(reboundWorld.body(id: "rebounder")!.impactSquish < 0.02,
              "border impact compression springs back to round within 0.25s")

        // Non-overlapping placement.
        let p0 = BubblePhysicsWorld.restingPosition(index: 0, radius: 50, bounds: screen)
        let p1 = BubblePhysicsWorld.restingPosition(
            index: 0,
            radius: 50,
            bounds: screen,
            existing: [BubbleBody(id: "first", position: p0, radius: 50)]
        )
        check(hypot(p1.x - p0.x, p1.y - p0.y) >= 100,
              "newly pinned bubbles avoid spawning on top of an existing bubble")

        // Apple Silicon SPU 22-byte Q16.16 accelerometer report decoding & dead-zone.
        func makeSPUReport(gx: Double, gy: Double, gz: Double) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: 22)
            func writeI32(_ val: Int32, at offset: Int) {
                let u = UInt32(bitPattern: val)
                bytes[offset] = UInt8(u & 0xFF)
                bytes[offset + 1] = UInt8((u >> 8) & 0xFF)
                bytes[offset + 2] = UInt8((u >> 16) & 0xFF)
                bytes[offset + 3] = UInt8((u >> 24) & 0xFF)
            }
            writeI32(Int32(gx * 65_536.0), at: 6)
            writeI32(Int32(gy * 65_536.0), at: 10)
            writeI32(Int32(gz * 65_536.0), at: 14)
            return bytes
        }
        let flatReport = makeSPUReport(gx: 0.01, gy: -0.02, gz: -0.99)
        let decodedFlat = flatReport.withUnsafeBufferPointer { ptr in
            BubbleTiltProvider.decodeReport(ptr.baseAddress!, length: ptr.count)
        }
        check(decodedFlat != nil, "22-byte Apple Silicon SPU Q16.16 report decodes cleanly")
        let tiltTester = BubbleTiltProvider()
        tiltTester.ingestHardwareAcceleration(ax: decodedFlat!.dx, ay: decodedFlat!.dy)
        check(tiltTester.source == .hardwareSensor && tiltTester.isHardwareTiltAvailable,
              "ingesting a valid SPU report activates hardwareSensor mode")
        check(tiltTester.gravityVector == .zero,
              "a flat MacBook within the dead-zone produces zero lateral gravity")

        let rightForwardTilt = makeSPUReport(gx: 0.35, gy: -0.40, gz: -0.84)
        let decodedRightForward = rightForwardTilt.withUnsafeBufferPointer { ptr in
            BubbleTiltProvider.decodeReport(ptr.baseAddress!, length: ptr.count)
        }
        for _ in 0..<25 {
            tiltTester.ingestHardwareAcceleration(ax: decodedRightForward!.dx, ay: decodedRightForward!.dy)
        }
        check(tiltTester.gravityVector.dx > 0.2 && tiltTester.gravityVector.dy < -0.2,
              "tilting the MacBook right and forward produces a smooth downhill 2D gravity vector")

        let leftBackTilt = makeSPUReport(gx: -0.35, gy: 0.40, gz: -0.84)
        let decodedLeftBack = leftBackTilt.withUnsafeBufferPointer { ptr in
            BubbleTiltProvider.decodeReport(ptr.baseAddress!, length: ptr.count)
        }
        for _ in 0..<30 {
            tiltTester.ingestHardwareAcceleration(ax: decodedLeftBack!.dx, ay: decodedLeftBack!.dy)
        }
        check(tiltTester.gravityVector.dx < -0.2 && tiltTester.gravityVector.dy > 0.2,
              "tilting the MacBook left and back produces an opposite 2D gravity vector")

        // Stand calibration: calibrateFlat() zeroes out a tilted stand, resetCalibration() restores it.
        let standTester = BubbleTiltProvider()
        for _ in 0..<25 {
            standTester.ingestHardwareAcceleration(ax: 0, ay: -0.26)
        }
        check(standTester.gravityVector.dy < -0.3,
              "an angled stand posture initially registers downward gravity")
        standTester.calibrateFlat()
        check(standTester.isCalibrated && standTester.gravityVector == .zero,
              "calibrating flat zeroes out the angled stand posture")
        for _ in 0..<10 {
            standTester.ingestHardwareAcceleration(ax: 0, ay: -0.26)
        }
        check(standTester.gravityVector == .zero,
              "continued readings at the calibrated stand angle remain weightless")
        standTester.resetCalibration()
        for _ in 0..<25 {
            standTester.ingestHardwareAcceleration(ax: 0, ay: -0.26)
        }
        check(!standTester.isCalibrated && standTester.gravityVector.dy < -0.3,
              "resetting calibration restores natural downward gravity")

        // Noise suppression around flat keeps gravityVector strictly zero.
        let noiseTester = BubbleTiltProvider()
        for stepIdx in 0..<20 {
            let jitterX = (stepIdx.isMultiple(of: 2) ? 0.004 : -0.004)
            let jitterY = (stepIdx.isMultiple(of: 3) ? -0.003 : 0.003)
            noiseTester.ingestHardwareAcceleration(ax: jitterX, ay: jitterY)
        }
        check(noiseTester.gravityVector == .zero,
              "sub-threshold sensor jitter around flat never wakes gravity")

        // BubbleSettings.preferVirtualTilt defaults to false, round-trips, and decodes cleanly from legacy JSON.
        check(!BubbleSettings.default.preferVirtualTilt,
              "BubbleSettings.preferVirtualTilt defaults to false so hardware tilt runs automatically")
        var preferSettings = BubbleSettings()
        preferSettings.preferVirtualTilt = true
        let encodedPrefer = try! JSONEncoder().encode(preferSettings)
        let decodedPrefer = try! JSONDecoder().decode(BubbleSettings.self, from: encodedPrefer)
        check(decodedPrefer.preferVirtualTilt == true,
              "BubbleSettings.preferVirtualTilt round-trips through JSON")
        let legacyWithoutPrefer = try! JSONDecoder().decode(BubbleSettings.self, from: Data("{}".utf8))
        check(!legacyWithoutPrefer.preferVirtualTilt,
              "legacy settings JSON without preferVirtualTilt defaults to false")

        // Physics integration: ~12° leftward hardware tilt detaches a right-edge-adhered bubble.
        let physicsTilt = BubbleTiltProvider()
        for _ in 0..<25 {
            physicsTilt.ingestHardwareAcceleration(ax: -0.21, ay: 0)
        }
        var tiltDetachWorld = BubblePhysicsWorld(bodies: [
            BubbleBody(id: "rightAdhered", position: CGPoint(x: 1200 - 40, y: 400),
                       radius: 40, adheredEdge: .right, squish: 1.0)
        ])
        let tiltCohesionSettings = BubbleSettings()
        for _ in 0..<30 {
            tiltDetachWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: tiltCohesionSettings,
                                 gravity: physicsTilt.gravityVector)
        }
        let detached = tiltDetachWorld.body(id: "rightAdhered")!
        check(detached.adheredEdge == nil && detached.velocity.dx < -30 && detached.position.x < 1200 - 40 - 10,
              "tilting ~12° left detaches a right-edge-adhered bubble and rolls it leftward")

        // Continuous liveGravityVector updates smoothly on tiny tilt changes while onGravityWakeNeeded ignores flat noise.
        let smoothTilt = BubbleTiltProvider()
        var wakeCount = 0
        smoothTilt.onGravityWakeNeeded = { wakeCount += 1 }
        for stepIdx in 0..<10 {
            smoothTilt.ingestHardwareAcceleration(ax: stepIdx.isMultiple(of: 2) ? 0.005 : -0.005, ay: 0)
        }
        check(wakeCount == 0 && smoothTilt.liveGravityVector == .zero,
              "onGravityWakeNeeded never fires for flat sensor jitter")
        for _ in 0..<25 {
            smoothTilt.ingestHardwareAcceleration(ax: 0.25, ay: 0)
        }
        let wakesAfterTilt = wakeCount
        let prevLiveX = smoothTilt.liveGravityVector.dx
        let prevPublishedX = smoothTilt.gravityVector.dx
        smoothTilt.ingestHardwareAcceleration(ax: 0.27, ay: 0)
        check(wakesAfterTilt >= 1 && smoothTilt.liveGravityVector.dx > prevLiveX
              && smoothTilt.gravityVector.dx == prevPublishedX,
              "liveGravityVector tracks micro-tilt continuously without waiting for UI publish threshold")

        // MARK: Bubble-to-bubble cohesion, Plateau contours, and wooden stick

        // Nearby slow bubbles draw together cleanly without overlap and form neighborContacts.
        var pairCohesionWorld = BubblePhysicsWorld(bodies: [
            bubble("pA", x: 500, y: 400, radius: 40),
            bubble("pB", x: 590, y: 400, radius: 40) // gap = 10pt (< bubbleCohesionBand = 16pt)
        ])
        for _ in 0..<120 {
            pairCohesionWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        }
        let cohA = pairCohesionWorld.body(id: "pA")!
        let cohB = pairCohesionWorld.body(id: "pB")!
        let cohDist = hypot(cohB.position.x - cohA.position.x, cohB.position.y - cohA.position.y)
        check(cohDist >= 79.5 && cohDist < 81.5,
              "bubble-to-bubble cohesion draws nearby bubbles together without overlapping (got \(cohDist))")
        check((cohA.neighborContacts.first?.strength ?? 0) > 0.7 && (cohB.neighborContacts.first?.strength ?? 0) > 0.7,
              "touching cohered bubbles build mutual meniscus contact strength")
        check(pairCohesionWorld.isIdle(settings: cohesionSettings, gravity: noGravity),
              "cohered bubble pair settles cleanly to idle")

        // Dragging one cohered bubble past bubbleCohesionBreakaway detaches neighborContacts.
        pairCohesionWorld.beginDrag(id: "pB", at: cohB.position, time: 0)
        pairCohesionWorld.drag(id: "pB", to: CGPoint(x: cohA.position.x + 120, y: 400), time: 0.016)
        pairCohesionWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        check(pairCohesionWorld.body(id: "pA")!.neighborContacts.isEmpty
              && pairCohesionWorld.body(id: "pB")!.neighborContacts.isEmpty,
              "dragging a cohered bubble past breakaway distance detaches neighbor cohesion cleanly")

        // Energetic bubble-to-bubble collision with cohesion enabled rebounds cleanly without sticking.
        var bouncePairWorld = BubblePhysicsWorld(bodies: [
            bubble("striker", x: 400, y: 400, radius: 40, velocity: CGVector(dx: 360, dy: 0)),
            bubble("receiver", x: 484, y: 400, radius: 40)
        ])
        for _ in 0..<6 {
            bouncePairWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        }
        let postStrike = bouncePairWorld.body(id: "striker")!
        let postRecv = bouncePairWorld.body(id: "receiver")!
        check(postRecv.velocity.dx > 180 && postStrike.bubbleCollisionCooldown > 0,
              "energetic bubble collision rebounds cleanly and triggers cohesion cooldown")

        // Moderate-speed bubble collision (< bubbleBounceSpeedThreshold) coheres and sticks together when cohesion is enabled.
        var softStickWorld = BubblePhysicsWorld(bodies: [
            bubble("softStriker", x: 400, y: 400, radius: 40, velocity: CGVector(dx: 180, dy: 0)),
            bubble("softReceiver", x: 484, y: 400, radius: 40)
        ])
        for _ in 0..<60 {
            softStickWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        }
        let softA = softStickWorld.body(id: "softStriker")!
        let softB = softStickWorld.body(id: "softReceiver")!
        let softDist = hypot(softB.position.x - softA.position.x, softB.position.y - softA.position.y)
        check(softA.bubbleCollisionCooldown == 0 && softB.bubbleCollisionCooldown == 0
              && softDist >= 79.5 && softDist < 82.0
              && (softA.neighborContacts.first?.strength ?? 0) > 0.6
              && (softB.neighborContacts.first?.strength ?? 0) > 0.6
              && abs(softA.velocity.dx - softB.velocity.dx) < 5.0,
              "moderate-speed collision below bounce threshold sticks together cleanly (dist=\(softDist), dv=\(abs(softA.velocity.dx - softB.velocity.dx)))")

        // Same moderate-speed collision still bounces elastically apart when edgeCohesionEnabled == false.
        var softBounceOffWorld = BubblePhysicsWorld(bodies: [
            bubble("offStriker", x: 400, y: 400, radius: 40, velocity: CGVector(dx: 180, dy: 0)),
            bubble("offReceiver", x: 484, y: 400, radius: 40)
        ])
        for _ in 0..<6 {
            softBounceOffWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        }
        let offA = softBounceOffWorld.body(id: "offStriker")!
        let offB = softBounceOffWorld.body(id: "offReceiver")!
        let offDist = hypot(offB.position.x - offA.position.x, offB.position.y - offA.position.y)
        check(offB.velocity.dx > 100 && offDist > 84.0,
              "moderate-speed collision rebounds elastically when cohesion is disabled (vxB=\(offB.velocity.dx), dist=\(offDist))")

        // BubbleCohesionGeometry computes flattened edge & pair menisci + valid closed contour paths.
        let cornerBody = BubbleBody(
            id: "corner",
            position: CGPoint(x: screen.maxX - 45, y: screen.maxY - 45),
            radius: 45,
            adheredEdge: .right,
            squish: 1.0,
            edgeSquishes: [.right: 1.0, .top: 0.92]
        )
        let partnerBody = BubbleBody(
            id: "partner",
            position: CGPoint(x: screen.maxX - 135, y: screen.maxY - 45),
            radius: 45,
            neighborContacts: [
                BubbleNeighborContact(
                    partnerID: "corner",
                    normal: CGVector(dx: 1, dy: 0),
                    gap: 0,
                    strength: 1.0,
                    partnerRadius: 45
                )
            ]
        )
        var cornerWithPartner = cornerBody
        cornerWithPartner.neighborContacts = [
            BubbleNeighborContact(
                partnerID: "partner",
                normal: CGVector(dx: -1, dy: 0),
                gap: 0,
                strength: 1.0,
                partnerRadius: 45
            )
        ]
        let geoLayout = BubbleCohesionGeometry.computeLayout(
            bodies: [cornerWithPartner, partnerBody],
            colorsByID: ["corner": "#FFFFFF", "partner": "#5AC8FA"],
            bounds: screen,
            cohesionEnabled: true
        )
        check(geoLayout.edgeMenisci.count == 2,
              "corner bubble generates meniscus geometry for both adhered edges")
        check(geoLayout.pairMenisci.count == 1,
              "cohering pair generates exactly one shared Plateau septum")
        let cornerLayout = geoLayout.bubblesByID["corner"]!
        check(cornerLayout.clipPlanes.count == 3,
              "corner bubble with neighbor contact has 3 flattening planes (2 walls + 1 septum)")
        let contourPath = BubbleCohesionGeometry.makeBubbleContourPath(
            radius: cornerLayout.radius,
            clipPlanes: cornerLayout.clipPlanes,
            center: CGPoint(x: cornerLayout.radius, y: cornerLayout.radius)
        )
        check(!contourPath.isEmpty && contourPath.boundingBox.width <= cornerLayout.radius * 2.0 + 0.5,
              "makeBubbleContourPath generates a bounded closed contour path for multi-contact flattening")

        // Cohesion C1 smoothness at edge band boundary: no abrupt 1-frame snap jump.
        var edgeSmoothWorld = BubblePhysicsWorld(bodies: [
            bubble("edgeSmooth", x: screen.maxX - 40 - (BubblePhysicsTuning.cohesionBand - 0.5), y: 400, radius: 40)
        ])
        let edgeStartX = edgeSmoothWorld.body(id: "edgeSmooth")!.position.x
        edgeSmoothWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        let edgeDeltaX = abs(edgeSmoothWorld.body(id: "edgeSmooth")!.position.x - edgeStartX)
        check(edgeDeltaX < 1.5,
              "edge cohesion enters band smoothly without a sudden snap jump (dx=\(edgeDeltaX))")

        // Pair cohesion C1 smoothness at pair band boundary.
        var pairSmoothWorld = BubblePhysicsWorld(bodies: [
            bubble("psA", x: 500, y: 400, radius: 40),
            bubble("psB", x: 500 + 80 + (BubblePhysicsTuning.bubbleCohesionBand - 0.5), y: 400, radius: 40)
        ])
        let psStartDist = pairSmoothWorld.body(id: "psB")!.position.x - pairSmoothWorld.body(id: "psA")!.position.x
        pairSmoothWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        let psEndDist = pairSmoothWorld.body(id: "psB")!.position.x - pairSmoothWorld.body(id: "psA")!.position.x
        check(abs(psStartDist - psEndDist) < 1.5,
              "pair cohesion enters band smoothly without an abrupt jump")

        // Dragged edge squish ramps smoothly and imparts gentle recoil on breakaway.
        var dragSmoothWorld = BubblePhysicsWorld(bodies: [
            bubble("dragEdge", x: screen.maxX - 40 - 14, y: 400, radius: 40)
        ])
        dragSmoothWorld.beginDrag(id: "dragEdge", at: dragSmoothWorld.body(id: "dragEdge")!.position, time: 0)
        dragSmoothWorld.drag(id: "dragEdge", to: CGPoint(x: screen.maxX - 40 - 1, y: 400), time: 0.016)
        dragSmoothWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        let sqStep1 = dragSmoothWorld.body(id: "dragEdge")!.squish
        for i in 2...12 {
            dragSmoothWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
            _ = i
        }
        let sqSettled = dragSmoothWorld.body(id: "dragEdge")!.squish
        check(sqStep1 > 0.05 && sqStep1 < 0.7 && sqSettled > sqStep1,
              "dragged edge squish eases smoothly instead of jumping instantaneously (step1=\(sqStep1), settled=\(sqSettled))")
        dragSmoothWorld.drag(id: "dragEdge", to: CGPoint(x: screen.maxX - 40 - 60, y: 400), time: 0.25)
        dragSmoothWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: noGravity)
        let postBreak = dragSmoothWorld.body(id: "dragEdge")!
        check(postBreak.adheredEdge == nil && postBreak.squish == 0 && postBreak.impactSquish > 0.05,
              "pulling dragged bubble past breakaway zeroes squish and triggers gentle snap-back wobble")

        // BubbleCohesionGeometry continuity across visual gap == 0 and visualScalesByID scaling.
        let contContactA = BubbleBody(
            id: "cA",
            position: CGPoint(x: 400, y: 400),
            radius: 40,
            neighborContacts: [
                BubbleNeighborContact(partnerID: "cB", normal: CGVector(dx: 1, dy: 0), gap: 0.3, strength: 0.25, partnerRadius: 40)
            ]
        )
        let contContactBJustGap = BubbleBody(
            id: "cB",
            position: CGPoint(x: 480.3, y: 400),
            radius: 40,
            neighborContacts: [
                BubbleNeighborContact(partnerID: "cA", normal: CGVector(dx: -1, dy: 0), gap: 0.3, strength: 0.25, partnerRadius: 40)
            ]
        )
        let contContactBJustTouch = BubbleBody(
            id: "cB",
            position: CGPoint(x: 480.1, y: 400),
            radius: 40,
            neighborContacts: [
                BubbleNeighborContact(partnerID: "cA", normal: CGVector(dx: -1, dy: 0), gap: 0.1, strength: 0.25, partnerRadius: 40)
            ]
        )
        let layoutJustGap = BubbleCohesionGeometry.computeLayout(
            bodies: [contContactA, contContactBJustGap],
            bounds: screen,
            cohesionEnabled: true
        )
        let layoutJustTouch = BubbleCohesionGeometry.computeLayout(
            bodies: [contContactA, contContactBJustTouch],
            bounds: screen,
            cohesionEnabled: true
        )
        let gapPair = layoutJustGap.pairMenisci.first!
        let touchPair = layoutJustTouch.pairMenisci.first!
        check(gapPair.contactBlend == 0 && touchPair.contactBlend < 0.05 && abs(touchPair.chordHalfWidth - gapPair.chordHalfWidth) < 5.0,
              "BubbleCohesionGeometry transitions continuously across gap=0 without chord jumps")

        let scaledLayout = BubbleCohesionGeometry.computeLayout(
            bodies: [
                BubbleBody(id: "sA", position: CGPoint(x: 400, y: 400), radius: 40,
                           neighborContacts: [BubbleNeighborContact(partnerID: "sB", normal: CGVector(dx: 1, dy: 0), gap: 0, strength: 1.0, partnerRadius: 40)]),
                BubbleBody(id: "sB", position: CGPoint(x: 480, y: 400), radius: 40,
                           neighborContacts: [BubbleNeighborContact(partnerID: "sA", normal: CGVector(dx: -1, dy: 0), gap: 0, strength: 1.0, partnerRadius: 40)])
            ],
            visualScalesByID: ["sA": 1.042, "sB": 1.0],
            bounds: screen,
            cohesionEnabled: true
        )
        check((scaledLayout.pairMenisci.first?.radiusA ?? 0) > 41.5,
              "BubbleCohesionGeometry incorporates live visualScalesByID into meniscus radii")

        // Smooth-min contour rounds flattening corners smoothly while remaining flush at contact center.
        let singlePlane = BubbleClipPlane(normal: CGVector(dx: 1, dy: 0), distance: 34, laplaceSag: 0, chordHalfWidth: 21)
        let smoothPath = BubbleCohesionGeometry.makeBubbleContourPath(radius: 40, clipPlanes: [singlePlane], center: .zero)
        check(!smoothPath.isEmpty && smoothPath.boundingBox.maxX <= 34.5 && smoothPath.boundingBox.width <= 80.5,
              "smooth-min contour stays flush against flattening plane within circle bounds")

        // WoodenStickModel: top-left rest pose, hit testing, quick-tap cancel, long-press pierce, manual aim, and miss return.
        var stick = WoodenStickModel()
        stick.syncIdlePose(bounds: screen)
        let restPos = WoodenStickModel.restPosition(in: screen)
        check(restPos.x < screen.minX + 120 && restPos.y > screen.maxY - 120,
              "wooden stick rests in the top-left corner of the screen")
        check(stick.contains(screenPoint: restPos, in: screen),
              "wooden stick capsule hit-test detects clicks on the stick")
        check(!stick.contains(screenPoint: CGPoint(x: 900, y: 200), in: screen),
              "wooden stick capsule hit-test ignores distant desktop clicks")

        let offRayNear = bubble("nearTask", x: 180, y: 520, radius: 44)
        let farTarget = bubble("farTask", x: 860, y: 620, radius: 44)

        // Quick tap (< 0.22s) cancels cleanly without launching.
        stick.beginHold(at: restPos, time: 1.0, bounds: screen, bodies: [offRayNear, farTarget])
        _ = stick.step(dt: 1.0 / 60.0, now: 1.08, bounds: screen, bodies: [offRayNear, farTarget], pierceableIDs: ["farTask"])
        let launchedQuickTap = stick.endHold(time: 1.09, bounds: screen, bodies: [offRayNear, farTarget])
        check(!launchedQuickTap && stick.phase == .idle,
              "quick tap on wooden stick cancels cleanly without launching")

        // In-place long press (>= 0.22s) arms at restAngle with NO auto-locking onto nearby bubbles.
        stick.beginHold(at: restPos, time: 2.0, bounds: screen, bodies: [offRayNear, farTarget])
        let armedEvent = stick.step(dt: 1.0 / 60.0, now: 2.26, bounds: screen, bodies: [offRayNear, farTarget], pierceableIDs: ["farTask"])
        check(armedEvent == .armed && stick.isArmed && stick.lockedTargetID == nil
              && stick.lockedTargetPoint == nil && abs(stick.angle - WoodenStickModel.restAngle) < 1e-4,
              "holding the wooden stick arms at restAngle without auto-locking onto nearby bubbles")
        let launchedLongPress = stick.endHold(time: 2.30, bounds: screen, bodies: [offRayNear, farTarget])
        check(launchedLongPress && stick.phase == .flying,
              "releasing an armed wooden stick launches it into flight")

        var inPlacePiercedID: String?
        var simNow = 2.30
        for _ in 0..<240 {
            simNow += 1.0 / 120.0
            let ev = stick.step(dt: 1.0 / 120.0, now: simNow, bounds: screen, bodies: [offRayNear, farTarget], pierceableIDs: ["farTask"])
            if case .pierced(let id, _, _) = ev {
                inPlacePiercedID = id
            }
            if stick.phase == .idle { break }
        }
        check(inPlacePiercedID == nil && stick.phase == .idle,
              "launching without aiming flies along restAngle instead of homing into off-angle bubbles")

        // Manual drag-aim aims strictly at the cursor direction (no magnetic lock) and pierces a COMPLETED bubble in its path.
        stick.beginHold(at: restPos, time: 5.0, bounds: screen, bodies: [offRayNear, farTarget])
        stick.updateHold(cursor: farTarget.position, time: 5.15, bounds: screen, bodies: [offRayNear, farTarget])
        _ = stick.step(dt: 1.0 / 60.0, now: 5.16, bounds: screen, bodies: [offRayNear, farTarget], pierceableIDs: ["farTask"])
        let expectedFarAngle = atan2(farTarget.position.y - restPos.y, farTarget.position.x - restPos.x)
        check(stick.hasManualAim && stick.isArmed && stick.lockedTargetID == nil
              && stick.lockedTargetPoint == nil && abs(stick.angle - expectedFarAngle) < 1e-4,
              "manual drag-aim points directly toward cursor without magnetic locking")
        _ = stick.endHold(time: 5.18, bounds: screen, bodies: [offRayNear, farTarget])
        var manualPiercedID: String?
        simNow = 5.18
        for _ in 0..<240 {
            simNow += 1.0 / 120.0
            if case .pierced(let id, _, _) = stick.step(dt: 1.0 / 120.0, now: simNow, bounds: screen, bodies: [offRayNear, farTarget], pierceableIDs: ["farTask"]) {
                manualPiercedID = id
            }
            if stick.phase == .idle { break }
        }
        check(manualPiercedID == "farTask",
              "manually aimed stick pierces a completed bubble directly on its trajectory")

        // Aiming directly at an INCOMPLETE bubble deflects cleanly and never pierces it.
        stick.beginHold(at: restPos, time: 5.8, bounds: screen, bodies: [farTarget])
        stick.updateHold(cursor: farTarget.position, time: 5.95, bounds: screen, bodies: [farTarget])
        _ = stick.step(dt: 1.0 / 60.0, now: 5.96, bounds: screen, bodies: [farTarget], pierceableIDs: [])
        _ = stick.endHold(time: 5.98, bounds: screen, bodies: [farTarget])
        var incompletePiercedID: String?
        var incompleteDeflectedID: String?
        simNow = 5.98
        for _ in 0..<240 {
            simNow += 1.0 / 120.0
            let ev = stick.step(dt: 1.0 / 120.0, now: simNow, bounds: screen, bodies: [farTarget], pierceableIDs: [])
            if case .pierced(let id, _, _) = ev { incompletePiercedID = id }
            if case .deflected(let id, _, _) = ev { incompleteDeflectedID = id }
            if stick.phase == .idle { break }
        }
        check(incompletePiercedID == nil && incompleteDeflectedID == "farTask" && stick.phase == .idle,
              "incomplete bubble deflects the wooden stick and cannot be pierced")

        // Aiming slightly outside a bubble's radius does NOT magnetically snap onto it.
        let nearMissTarget = bubble("nearMiss", x: 500, y: 500, radius: 40)
        let aimDir = CGVector(dx: nearMissTarget.position.x - restPos.x, dy: nearMissTarget.position.y - restPos.y)
        let aimLen = hypot(aimDir.dx, aimDir.dy)
        let perpN = CGVector(dx: -aimDir.dy / aimLen, dy: aimDir.dx / aimLen)
        let offEdgeCursor = CGPoint(x: nearMissTarget.position.x + perpN.dx * 50.0, y: nearMissTarget.position.y + perpN.dy * 50.0)
        stick.beginHold(at: restPos, time: 6.5, bounds: screen, bodies: [nearMissTarget])
        stick.updateHold(cursor: offEdgeCursor, time: 6.65, bounds: screen, bodies: [nearMissTarget])
        _ = stick.step(dt: 1.0 / 60.0, now: 6.66, bounds: screen, bodies: [nearMissTarget], pierceableIDs: ["nearMiss"])
        _ = stick.endHold(time: 6.68, bounds: screen, bodies: [nearMissTarget])
        var nearMissPiercedID: String?
        simNow = 6.68
        for _ in 0..<240 {
            simNow += 1.0 / 120.0
            if case .pierced(let id, _, _) = stick.step(dt: 1.0 / 120.0, now: simNow, bounds: screen, bodies: [nearMissTarget], pierceableIDs: ["nearMiss"]) {
                nearMissPiercedID = id
            }
            if stick.phase == .idle { break }
        }
        check(nearMissPiercedID == nil && stick.phase == .idle,
              "aiming beside a bubble misses cleanly instead of snapping onto it")

        // Missing all bubbles flies out of bounds and returns smoothly to .idle.
        stick.beginHold(at: restPos, time: 8.0, bounds: screen, bodies: [])
        _ = stick.step(dt: 1.0 / 60.0, now: 8.30, bounds: screen, bodies: [], pierceableIDs: [])
        _ = stick.endHold(time: 8.30, bounds: screen, bodies: [])
        simNow = 8.30
        for _ in 0..<240 {
            simNow += 1.0 / 120.0
            _ = stick.step(dt: 1.0 / 60.0, now: simNow, bounds: screen, bodies: [], pierceableIDs: [])
            if stick.phase == .idle { break }
        }
        check(stick.phase == .idle,
              "a launched wooden stick that misses all bubbles returns cleanly to rest")

        // Completing a pinned task marks pendingBubblePop = true until pierced/dismissed.
        let pierceStore = temporaryStore()
        pierceStore.shouldMarkCompletedPinnedForPop = { true }
        let pierceEntry = Entry(title: "Pierced Task", kind: .task, pinnedToDesktop: true)
        check(pierceStore.save(pierceEntry, replacing: nil), "saving a pinned entry for pierce completion succeeds")
        check(pierceStore.pinnedEntries.count == 1, "pinned entry starts visible as a desktop bubble")
        pierceStore.toggle(pierceEntry.id)
        check(pierceStore.entries.first(where: { $0.id == pierceEntry.id })?.done == true
              && pierceStore.pinnedEntries.isEmpty
              && pierceStore.pendingPopEntries.map(\.id) == [pierceEntry.id]
              && pierceStore.desktopBubbleEntries.map(\.id) == [pierceEntry.id],
              "ticking a pinned task keeps it in desktopBubbleEntries as pendingBubblePop with a red dot")
        pierceStore.dismissPoppedBubble(pierceEntry.id)
        check(pierceStore.entries.first(where: { $0.id == pierceEntry.id })?.done == true
              && pierceStore.pendingPopEntries.isEmpty
              && pierceStore.desktopBubbleEntries.isEmpty,
              "dismissPoppedBubble removes the completed bubble while keeping the task done")

        // Reopening or unpinning clears pendingBubblePop.
        pierceStore.toggle(pierceEntry.id)
        pierceStore.toggle(pierceEntry.id)
        check(pierceStore.pendingPopEntries.map(\.id) == [pierceEntry.id],
              "re-completing a pinned entry re-arms pendingBubblePop")
        pierceStore.toggle(pierceEntry.id)
        check(pierceStore.pendingPopEntries.isEmpty,
              "reopening a completed pinned entry clears pendingBubblePop")
        pierceStore.toggle(pierceEntry.id)
        pierceStore.togglePin(pierceEntry.id)
        check(pierceStore.pendingPopEntries.isEmpty && pierceStore.desktopBubbleEntries.isEmpty,
              "unpinning a pending-pop entry clears pendingBubblePop")

        // Repeating pinned entry marks pendingBubblePop only on the completed copy.
        let repeatPopStore = temporaryStore()
        repeatPopStore.shouldMarkCompletedPinnedForPop = { true }
        let repeatPinned = Entry(
            title: "Daily Stretch",
            kind: .task,
            date: DateText.day(.now),
            repeatRule: RepeatRule(unit: .day, interval: 1),
            pinnedToDesktop: true
        )
        _ = repeatPopStore.save(repeatPinned, replacing: nil)
        repeatPopStore.toggle(repeatPinned.id)
        let finishedCopy = repeatPopStore.entries.first { $0.id == repeatPinned.id }
        let upcomingCopy = repeatPopStore.entries.first { $0.id != repeatPinned.id }
        check(finishedCopy?.done == true && finishedCopy?.pendingBubblePop == true
              && upcomingCopy?.done == false && upcomingCopy?.pendingBubblePop == nil,
              "completing a repeating pinned task sets pendingBubblePop only on the finished occurrence")

        // MARK: Desktop Stickies Mode, Customization, Geometry & Inline Notes

        // Legacy BubbleSettings JSON without displayMode or sticky defaults cleanly to .bubbles + StickySettings.default.
        let legacyBubbleSettingsJSON = """
        {
          "bubblesEnabled": true,
          "defaultColorHex": "#5AC8FA",
          "opacity": 0.35
        }
        """
        let decodedLegacySettings = try? JSONDecoder().decode(
            BubbleSettings.self,
            from: Data(legacyBubbleSettingsJSON.utf8)
        )
        check(decodedLegacySettings?.displayMode == .bubbles,
              "legacy BubbleSettings JSON defaults displayMode to .bubbles")
        check(decodedLegacySettings?.sticky == StickySettings.default,
              "legacy BubbleSettings JSON defaults sticky settings to StickySettings.default")
        check(decodedLegacySettings?.woodenStickEnabled == true && BubbleSettings.default.woodenStickEnabled == true,
              "woodenStickEnabled defaults to true and decodes safely from legacy JSON")

        var stickDisabledSettings = BubbleSettings()
        stickDisabledSettings.woodenStickEnabled = false
        let encodedStickDisabled = try! JSONEncoder().encode(stickDisabledSettings)
        let decodedStickDisabled = try! JSONDecoder().decode(BubbleSettings.self, from: encodedStickDisabled)
        check(decodedStickDisabled.woodenStickEnabled == false,
              "woodenStickEnabled round-trips through JSON when disabled")

        // DesktopDisplayMode + StickySettings round-trip and clamping.
        var stickyBubbleSettings = BubbleSettings()
        stickyBubbleSettings.displayMode = .stickies
        stickyBubbleSettings.sticky.defaultColorHex = "c5e5ff"
        stickyBubbleSettings.sticky.opacity = 1.8
        stickyBubbleSettings.sticky.cornerRadius = -5
        stickyBubbleSettings.sticky.fontSize = .nan
        stickyBubbleSettings.sticky.defaultWidth = 900
        stickyBubbleSettings.sticky.defaultHeight = 40
        stickyBubbleSettings.sticky.fontStyle = .handwritten
        stickyBubbleSettings.sticky.surfaceStyle = .frosted
        stickyBubbleSettings.sticky.inkMode = .custom
        stickyBubbleSettings.sticky.customInkColorHex = "not-hex"
        let clampedStickySettings = stickyBubbleSettings.clamped
        check(clampedStickySettings.displayMode == .stickies,
              "displayMode switches to .stickies")
        check(clampedStickySettings.sticky.defaultColorHex == "#C5E5FF",
              "sticky defaultColorHex normalizes to #RRGGBB")
        check(clampedStickySettings.sticky.opacity == StickySettings.opacityRange.upperBound,
              "sticky opacity clamps to upper bound")
        check(clampedStickySettings.sticky.cornerRadius == StickySettings.cornerRadiusRange.lowerBound,
              "sticky cornerRadius clamps to lower bound")
        check(clampedStickySettings.sticky.fontSize == StickySettings.default.fontSize,
              "NaN sticky fontSize falls back safely to default")
        check(clampedStickySettings.sticky.defaultWidth == StickySettings.widthRange.upperBound
              && clampedStickySettings.sticky.defaultHeight == StickySettings.heightRange.lowerBound,
              "sticky defaultWidth and defaultHeight clamp to valid ranges")
        check(clampedStickySettings.sticky.customInkColorHex == StickyColor.darkInkHex,
              "invalid custom ink hex falls back cleanly to dark ink")

        if let encodedSettings = try? JSONEncoder().encode(clampedStickySettings),
           let decodedSettings = try? JSONDecoder().decode(BubbleSettings.self, from: encodedSettings) {
            check(decodedSettings == clampedStickySettings,
                  "BubbleSettings with stickies mode and full customization round-trips through JSON")
        } else {
            check(false, "BubbleSettings with stickies mode encodes and decodes cleanly")
        }

        // StickyColor luminance & auto-contrast ink resolution.
        check(StickyColor.isLight("#FFF3A1") == true,
              "Butter Yellow is classified as a light sticky background")
        check(StickyColor.isLight("#2C313A") == false,
              "Slate Charcoal is classified as a dark sticky background")
        check(StickyColor.resolvedInkHex(backgroundHex: "#FFF3A1", mode: .auto, customHex: "#00FF00") == StickyColor.darkInkHex,
              "auto ink picks dark ink on light sticky backgrounds")
        check(StickyColor.resolvedInkHex(backgroundHex: "#1B1E24", mode: .auto, customHex: "#00FF00") == StickyColor.lightInkHex,
              "auto ink picks light ink on dark sticky backgrounds")
        check(StickyColor.resolvedInkHex(backgroundHex: "#FFF3A1", mode: .custom, customHex: "1234ab") == "#1234AB",
              "custom ink mode normalizes and applies custom ink color")

        // StickyNoteState overrides, clamping & resetVisualOverrides preserving frame.
        var noteState = StickyNoteState()
        noteState.originX = 120
        noteState.originY = 480
        noteState.width = 260
        noteState.height = 220
        noteState.colorHex = "#ffd1df"
        noteState.opacity = 0.65
        noteState.fontStyle = .serif
        noteState.isLocked = true
        let clampedNote = noteState.clamped
        check(clampedNote.colorHex == "#FFD1DF" && clampedNote.hasVisualOverrides,
              "per-sticky state normalizes overrides and reports hasVisualOverrides")

        let stickyStateFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("StickyNotes-\(UUID().uuidString).json")
        let stateStore = StickyStateStore(storageURL: stickyStateFile)
        stateStore.update("note-1") { s in
            s = clampedNote
        }
        let reloadedStateStore = StickyStateStore(storageURL: stickyStateFile)
        check(reloadedStateStore.state(for: "note-1") == clampedNote,
              "StickyStateStore persists and reloads per-sticky geometry and overrides")
        reloadedStateStore.resetVisualOverrides(for: "note-1")
        let afterReset = reloadedStateStore.state(for: "note-1")
        check(!afterReset.hasVisualOverrides
              && afterReset.originX == 120 && afterReset.originY == 480
              && afterReset.width == 260 && afterReset.height == 220,
              "resetVisualOverrides clears visual overrides and lock while preserving sticky frame")

        // StickyResolvedAppearance precedence: per-sticky color > entry.bubbleColorHex > global sticky default.
        var colorPrecedenceEntry = Entry(title: "Sticky Task", kind: .task, pinnedToDesktop: true, bubbleColorHex: "#5AC8FA")
        var precedenceNote = StickyNoteState()
        precedenceNote.colorHex = "#FFD1DF"
        let resolvedFromNote = StickyResolvedAppearance.resolve(
            entry: colorPrecedenceEntry,
            settings: clampedStickySettings,
            noteState: precedenceNote
        )
        check(resolvedFromNote.colorHex == "#FFD1DF",
              "per-sticky color override takes precedence over entry and global colors")
        precedenceNote.colorHex = nil
        let resolvedFromEntry = StickyResolvedAppearance.resolve(
            entry: colorPrecedenceEntry,
            settings: clampedStickySettings,
            noteState: precedenceNote
        )
        check(resolvedFromEntry.colorHex == "#5AC8FA",
              "entry bubbleColorHex overrides global sticky default when per-sticky color is nil")
        colorPrecedenceEntry.bubbleColorHex = nil
        let resolvedFromGlobal = StickyResolvedAppearance.resolve(
            entry: colorPrecedenceEntry,
            settings: clampedStickySettings,
            noteState: precedenceNote
        )
        check(resolvedFromGlobal.colorHex == "#C5E5FF",
              "global sticky defaultColorHex applies when neither per-sticky nor entry overrides exist")

        // StickyLayoutGeometry: cascade placement, snapping, bounds clamping, and collapse top-edge anchoring.
        let screenBounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let firstCard = StickyLayoutGeometry.defaultCascadeFrame(
            index: 0,
            size: CGSize(width: 232, height: 196),
            bounds: screenBounds,
            existingFrames: []
        )
        let secondCard = StickyLayoutGeometry.defaultCascadeFrame(
            index: 1,
            size: CGSize(width: 232, height: 196),
            bounds: screenBounds,
            existingFrames: [firstCard]
        )
        check(!firstCard.intersects(secondCard) && screenBounds.contains(firstCard) && screenBounds.contains(secondCard),
              "defaultCascadeFrame places stickies without overlapping inside screen bounds")

        let collapsedCard = StickyLayoutGeometry.toggledCollapseFrame(
            currentFrame: firstCard,
            savedExpandedHeight: firstCard.height,
            collapse: true,
            bounds: screenBounds
        )
        check(abs(collapsedCard.maxY - firstCard.maxY) < 0.01
              && collapsedCard.height == StickyLayoutGeometry.collapsedHeight,
              "collapsing a sticky preserves its top edge maxY")
        let expandedCard = StickyLayoutGeometry.toggledCollapseFrame(
            currentFrame: collapsedCard,
            savedExpandedHeight: firstCard.height,
            collapse: false,
            bounds: screenBounds
        )
        check(expandedCard == firstCard,
              "expanding a collapsed sticky restores its exact original frame")

        let snapped = StickyLayoutGeometry.snappedOrigin(
            proposedOrigin: CGPoint(x: StickyLayoutGeometry.edgeMargin + 5, y: 300),
            size: CGSize(width: 232, height: 196),
            bounds: screenBounds,
            otherFrames: []
        )
        check(snapped.x == StickyLayoutGeometry.edgeMargin,
              "snappedOrigin snaps cleanly to screen edge margin within threshold")

        // StickyLayoutGeometry.magneticSnappedOrigin: hysteresis + neighbor proximity filtering.
        let magEngage = StickyLayoutGeometry.magneticSnappedOrigin(
            proposedOrigin: CGPoint(x: StickyLayoutGeometry.edgeMargin + 6, y: 300),
            size: CGSize(width: 232, height: 196),
            bounds: screenBounds,
            otherFrames: [],
            activeSnapX: nil,
            activeSnapY: nil
        )
        check(magEngage.origin.x == StickyLayoutGeometry.edgeMargin && magEngage.snappedX == StickyLayoutGeometry.edgeMargin,
              "magneticSnappedOrigin engages within engageThreshold")

        let magHold = StickyLayoutGeometry.magneticSnappedOrigin(
            proposedOrigin: CGPoint(x: StickyLayoutGeometry.edgeMargin + 11, y: 300),
            size: CGSize(width: 232, height: 196),
            bounds: screenBounds,
            otherFrames: [],
            activeSnapX: StickyLayoutGeometry.edgeMargin,
            activeSnapY: nil
        )
        check(magHold.origin.x == StickyLayoutGeometry.edgeMargin && magHold.snappedX == StickyLayoutGeometry.edgeMargin,
              "magneticSnappedOrigin holds snap with hysteresis inside releaseThreshold")

        let magRelease = StickyLayoutGeometry.magneticSnappedOrigin(
            proposedOrigin: CGPoint(x: StickyLayoutGeometry.edgeMargin + 15, y: 300),
            size: CGSize(width: 232, height: 196),
            bounds: screenBounds,
            otherFrames: [],
            activeSnapX: StickyLayoutGeometry.edgeMargin,
            activeSnapY: nil
        )
        check(magRelease.snappedX == nil && magRelease.origin.x == StickyLayoutGeometry.edgeMargin + 15,
              "magneticSnappedOrigin releases cleanly past releaseThreshold")

        let farSticky = CGRect(x: 600, y: 720, width: 200, height: 160)
        let nearSticky = CGRect(x: 360, y: 200, width: 200, height: 160)
        let magIgnoredFar = StickyLayoutGeometry.magneticSnappedOrigin(
            proposedOrigin: CGPoint(x: 604, y: 200),
            size: CGSize(width: 200, height: 160),
            bounds: screenBounds,
            otherFrames: [farSticky],
            activeSnapX: nil,
            activeSnapY: nil
        )
        check(magIgnoredFar.snappedX == nil && magIgnoredFar.origin.x == 604,
              "magneticSnappedOrigin ignores faraway stickies beyond neighborProximity")

        let magSnappedNear = StickyLayoutGeometry.magneticSnappedOrigin(
            proposedOrigin: CGPoint(x: 364, y: 204),
            size: CGSize(width: 200, height: 160),
            bounds: screenBounds,
            otherFrames: [nearSticky],
            activeSnapX: nil,
            activeSnapY: nil
        )
        check(magSnappedNear.snappedX == 360 && magSnappedNear.snappedY == 200,
              "magneticSnappedOrigin snaps to nearby stickies within neighborProximity")

        // StickyLayoutGeometry: priority & deadline urgency scoring, ordering, auto-sizing, and packing.
        let rearrangeNow = DateText.combine(
            day: DateText.parseDay("2026-12-21")!,
            time: DateText.parseTime("12:00")!
        )!
        let entryHighOverdue = Entry(id: "e1", title: "High Overdue", kind: .task, date: "2026-12-19", priority: .high, pinnedToDesktop: true)
        let entryHighToday = Entry(id: "e2", title: "High Today", kind: .task, date: "2026-12-21", priority: .high, pinnedToDesktop: true)
        let entryHigh2Days = Entry(id: "e3", title: "High 2d", kind: .task, date: "2026-12-23", priority: .high, pinnedToDesktop: true)
        let entryNormalOverdue = Entry(id: "e4", title: "Normal Overdue", kind: .task, date: "2026-12-19", priority: .normal, pinnedToDesktop: true)
        let entryHighNoDue = Entry(id: "e5", title: "High No Due", kind: .task, date: "", priority: .high, pinnedToDesktop: true)
        let entryNormal3Days = Entry(id: "e6", title: "Normal 3d", kind: .task, date: "2026-12-24", priority: .normal, pinnedToDesktop: true)
        let entryNormal14Days = Entry(id: "e7", title: "Normal 14d", kind: .task, date: "2027-01-04", priority: .normal, pinnedToDesktop: true)
        let entryNormalNoDue = Entry(id: "e8", title: "Normal No Due", kind: .task, date: "", priority: .normal, pinnedToDesktop: true)

        let expectedUrgencyOrder = [
            entryHighOverdue, entryHighToday, entryHigh2Days, entryNormalOverdue,
            entryHighNoDue, entryNormal3Days, entryNormal14Days, entryNormalNoDue
        ]
        let sortedUrgency = expectedUrgencyOrder.reversed().sorted {
            StickyLayoutGeometry.rearrangeOrder($0, $1, now: rearrangeNow)
        }
        check(sortedUrgency.map(\.id) == expectedUrgencyOrder.map(\.id),
              "rearrangeOrder ranks stickies strictly by priority and deadline urgency")

        let urgencyScores = expectedUrgencyOrder.map { StickyLayoutGeometry.urgencyScore(for: $0, now: rearrangeNow) }
        check(zip(urgencyScores, urgencyScores.dropFirst()).allSatisfy { $0 > $1 },
              "urgencyScore strictly decreases across priority/deadline tiers")

        let summativeNormal = Entry(
            id: "sum1",
            title: "Summative Essay",
            kind: .exam,
            date: "2026-12-25",
            priority: .normal,
            tags: [TaskTag.summative.rawValue],
            pinnedToDesktop: true
        )
        let plainNormalSameDay = Entry(
            id: "norm1",
            title: "Plain Task",
            kind: .task,
            date: "2026-12-25",
            priority: .normal,
            pinnedToDesktop: true
        )
        check(StickyLayoutGeometry.urgencyScore(for: summativeNormal, now: rearrangeNow)
              > StickyLayoutGeometry.urgencyScore(for: plainNormalSameDay, now: rearrangeNow),
              "Summative tag promotes normal entry to high urgency score")

        let sameDayEarly = Entry(id: "t1", title: "Morning Due", kind: .task, date: "2026-12-22", time: "09:00", priority: .normal, pinnedToDesktop: true)
        let sameDayLate = Entry(id: "t2", title: "Evening Due", kind: .task, date: "2026-12-22", time: "18:00", priority: .normal, pinnedToDesktop: true)
        check(StickyLayoutGeometry.urgencyScore(for: sameDayEarly, now: rearrangeNow)
              > StickyLayoutGeometry.urgencyScore(for: sameDayLate, now: rearrangeNow),
              "earlier time-of-day on the same due date scores higher urgency")

        let defaultStickySettings = StickySettings.default
        let urgentSize = StickyLayoutGeometry.targetSize(for: entryHighOverdue, settings: defaultStickySettings, now: rearrangeNow)
        let lowSize = StickyLayoutGeometry.targetSize(for: entryNormalNoDue, settings: defaultStickySettings, now: rearrangeNow)
        check(urgentSize.width > lowSize.width && urgentSize.height > lowSize.height,
              "higher-urgency sticky gets strictly wider and taller targetSize")
        let allSizesValid = expectedUrgencyOrder.allSatisfy { entry in
            let sz = StickyLayoutGeometry.targetSize(for: entry, settings: defaultStickySettings, now: rearrangeNow)
            return sz.width >= StickyLayoutGeometry.minWidth && sz.width <= StickyLayoutGeometry.maxWidth
                && sz.height >= StickyLayoutGeometry.minHeight && sz.height <= StickyLayoutGeometry.maxHeight
        }
        check(allSizesValid, "targetSize stays clamped within sticky min/max width and height bounds")

        // Mixed 6-entry layout: all inside bounds, zero overlaps, #1 at top-right with largest area.
        let rearrangeBounds = CGRect(x: 0, y: 0, width: 1440, height: 850)
        let mixedEntries = [entryNormalNoDue, entryHigh2Days, entryNormal3Days, entryHighOverdue, entryNormal14Days, entryHighToday]
        let mixedLayout = StickyLayoutGeometry.rearrangedLayout(
            entries: mixedEntries,
            states: [:],
            lockedFrames: [:],
            settings: defaultStickySettings,
            bounds: rearrangeBounds,
            now: rearrangeNow
        )
        let mixedAllInside = mixedLayout.allSatisfy { rearrangeBounds.contains($0.frame) }
        var mixedHasOverlap = false
        for i in 0..<mixedLayout.count {
            for j in (i + 1)..<mixedLayout.count {
                if mixedLayout[i].frame.intersects(mixedLayout[j].frame) {
                    mixedHasOverlap = true
                }
            }
        }
        let firstMixed = mixedLayout.first!
        let firstArea = firstMixed.frame.width * firstMixed.frame.height
        let isLargestArea = mixedLayout.allSatisfy { ($0.frame.width * $0.frame.height) <= firstArea + 0.01 }
        check(mixedLayout.count == 6 && mixedAllInside && !mixedHasOverlap,
              "rearrangedLayout places 6 mixed stickies inside bounds with zero overlaps")
        check(firstMixed.id == entryHighOverdue.id
              && abs(firstMixed.frame.maxX - (rearrangeBounds.maxX - StickyLayoutGeometry.edgeMargin)) < 0.01
              && abs(firstMixed.frame.maxY - (rearrangeBounds.maxY - StickyLayoutGeometry.edgeMargin)) < 0.01
              && isLargestArea,
              "most urgent sticky lands at top-right corner with the largest area")

        // Adaptive density packing with 14 entries in 1440x850.
        let manyEntries = (0..<14).map { idx in
            Entry(
                id: "m\(idx)",
                title: "Task \(idx)",
                kind: .task,
                date: DateText.day(Calendar.current.date(byAdding: .day, value: idx - 2, to: rearrangeNow)!),
                priority: idx % 3 == 0 ? .high : .normal,
                pinnedToDesktop: true
            )
        }
        let denseLayout = StickyLayoutGeometry.rearrangedLayout(
            entries: manyEntries,
            states: [:],
            lockedFrames: [:],
            settings: defaultStickySettings,
            bounds: rearrangeBounds,
            now: rearrangeNow
        )
        let denseAllInside = denseLayout.count == 14 && denseLayout.allSatisfy { rearrangeBounds.contains($0.frame) }
        var denseHasOverlap = false
        for i in 0..<denseLayout.count {
            for j in (i + 1)..<denseLayout.count {
                if denseLayout[i].frame.intersects(denseLayout[j].frame) {
                    denseHasOverlap = true
                }
            }
        }
        let denseAreas = denseLayout.map { $0.frame.width * $0.frame.height }
        let denseMonotonicArea = zip(denseAreas, denseAreas.dropFirst()).allSatisfy { $0 + 0.01 >= $1 }
        check(denseAllInside && !denseHasOverlap && denseMonotonicArea,
              "adaptive density packing fits 14 stickies in bounds with zero overlaps and monotonic area")

        // Locked stickies are skipped & avoided; collapsed stickies preserve collapsed height while updating expandedHeight.
        var lockedState = StickyNoteState()
        lockedState.isLocked = true
        let lockedObstacle = CGRect(x: 1120, y: 600, width: 260, height: 210)
        var collapsedState = StickyNoteState()
        collapsedState.isCollapsed = true
        collapsedState.height = 140
        let specialStates: [String: StickyNoteState] = [
            entryHighToday.id: lockedState,
            entryNormal3Days.id: collapsedState
        ]
        let specialLayout = StickyLayoutGeometry.rearrangedLayout(
            entries: [entryHighOverdue, entryHighToday, entryNormal3Days, entryNormalNoDue],
            states: specialStates,
            lockedFrames: [entryHighToday.id: lockedObstacle],
            settings: defaultStickySettings,
            bounds: rearrangeBounds,
            now: rearrangeNow
        )
        let lockedOmitted = !specialLayout.contains { $0.id == entryHighToday.id }
        let avoidsLocked = specialLayout.allSatisfy { !$0.frame.intersects(lockedObstacle) }
        let collapsedPlacement = specialLayout.first { $0.id == entryNormal3Days.id }
        let expectedCollapsedExpandedH = StickyLayoutGeometry.targetSize(
            for: entryNormal3Days,
            settings: defaultStickySettings,
            now: rearrangeNow
        ).height
        check(lockedOmitted && avoidsLocked,
              "rearrangedLayout omits locked stickies and avoids overlapping their frames")
        check(collapsedPlacement?.frame.height == StickyLayoutGeometry.collapsedHeight
              && collapsedPlacement?.expandedHeight == expectedCollapsedExpandedH,
              "collapsed sticky keeps collapsedHeight while computing updated expandedHeight")

        let rearrangeStateFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("StickyRearrange-\(UUID().uuidString).json")
        let rearrangeStore = StickyStateStore(storageURL: rearrangeStateFile)
        rearrangeStore.update(entryNormal3Days.id) {
            $0.isCollapsed = true
            $0.height = 140
        }
        rearrangeStore.applyRearrangedLayout(specialLayout)
        let persistedCollapsed = rearrangeStore.state(for: entryNormal3Days.id)
        check(persistedCollapsed.isCollapsed == true
              && persistedCollapsed.height == Double(expectedCollapsedExpandedH)
              && persistedCollapsed.originX == Double(collapsedPlacement!.frame.origin.x),
              "applyRearrangedLayout persists frame and expandedHeight while preserving isCollapsed")
        try? FileManager.default.removeItem(at: rearrangeStateFile)

        // Idempotency.
        let repeatLayout = StickyLayoutGeometry.rearrangedLayout(
            entries: mixedEntries,
            states: [:],
            lockedFrames: [:],
            settings: defaultStickySettings,
            bounds: rearrangeBounds,
            now: rearrangeNow
        )
        check(repeatLayout == mixedLayout,
              "rearrangedLayout is idempotent across repeated invocations")

        // StickyLayoutGeometry.resolvedScreenBounds: multi-monitor center containment, largest overlap, and fallback.
        let primaryScreen = (
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875)
        )
        let secondaryScreen = (
            frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055)
        )
        let fallbackBounds = primaryScreen.visibleFrame
        let cardOnSecondary = CGRect(x: 1800, y: 400, width: 232, height: 196)
        check(StickyLayoutGeometry.resolvedScreenBounds(
            for: cardOnSecondary,
            screenFrames: [primaryScreen, secondaryScreen],
            fallback: fallbackBounds
        ) == secondaryScreen.visibleFrame,
              "resolvedScreenBounds selects secondary visibleFrame when card center is inside secondary display")

        let cardStraddling = CGRect(x: 1380, y: 1200, width: 200, height: 160)
        let cardMostlySecondary = CGRect(x: 1390, y: 700, width: 200, height: 160)
        check(StickyLayoutGeometry.resolvedScreenBounds(
            for: cardMostlySecondary,
            screenFrames: [primaryScreen, secondaryScreen],
            fallback: fallbackBounds
        ) == secondaryScreen.visibleFrame,
              "resolvedScreenBounds picks screen with largest visibleFrame intersection when straddling")
        check(StickyLayoutGeometry.resolvedScreenBounds(
            for: cardStraddling,
            screenFrames: [primaryScreen, secondaryScreen],
            fallback: fallbackBounds
        ) == fallbackBounds,
              "resolvedScreenBounds falls back when card is outside all screens")

        // StickyLayoutGeometry.settledDropFrame: micro-move suppression, edge snap, option bypass, disabled snap, and secondary display.
        let nearEdgeStart = CGRect(x: StickyLayoutGeometry.edgeMargin + 5, y: 300, width: 232, height: 196)
        let microDrop = StickyLayoutGeometry.settledDropFrame(
            droppedFrame: CGRect(x: nearEdgeStart.origin.x + 0.4, y: nearEdgeStart.origin.y + 0.4, width: 232, height: 196),
            startFrame: nearEdgeStart,
            bounds: screenBounds,
            otherFrames: [],
            isCollapsed: false,
            snapEnabled: true,
            optionBypass: false
        )
        check(!microDrop.didMove && !microDrop.didSnap && microDrop.frame == nearEdgeStart,
              "settledDropFrame suppresses snapping and movement when dragged less than 1 pt")

        let edgeDropStart = CGRect(x: 200, y: 300, width: 232, height: 196)
        let edgeDrop = StickyLayoutGeometry.settledDropFrame(
            droppedFrame: CGRect(x: StickyLayoutGeometry.edgeMargin + 7, y: 300, width: 232, height: 196),
            startFrame: edgeDropStart,
            bounds: screenBounds,
            otherFrames: [],
            isCollapsed: false,
            snapEnabled: true,
            optionBypass: false
        )
        check(edgeDrop.didMove && edgeDrop.didSnap && edgeDrop.frame.origin.x == StickyLayoutGeometry.edgeMargin,
              "settledDropFrame snaps to screen edge margin when released within snapThreshold")

        let optionDrop = StickyLayoutGeometry.settledDropFrame(
            droppedFrame: CGRect(x: StickyLayoutGeometry.edgeMargin + 7, y: 300, width: 232, height: 196),
            startFrame: edgeDropStart,
            bounds: screenBounds,
            otherFrames: [],
            isCollapsed: false,
            snapEnabled: true,
            optionBypass: true
        )
        check(optionDrop.didMove && !optionDrop.didSnap && optionDrop.frame.origin.x == StickyLayoutGeometry.edgeMargin + 7,
              "settledDropFrame skips snapping when optionBypass is true")

        let snapOffDrop = StickyLayoutGeometry.settledDropFrame(
            droppedFrame: CGRect(x: StickyLayoutGeometry.edgeMargin + 7, y: 300, width: 232, height: 196),
            startFrame: edgeDropStart,
            bounds: screenBounds,
            otherFrames: [],
            isCollapsed: false,
            snapEnabled: false,
            optionBypass: false
        )
        check(snapOffDrop.didMove && !snapOffDrop.didSnap && snapOffDrop.frame.origin.x == StickyLayoutGeometry.edgeMargin + 7,
              "settledDropFrame skips snapping when snapEnabled is false")

        let secondaryDrop = StickyLayoutGeometry.settledDropFrame(
            droppedFrame: CGRect(x: secondaryScreen.visibleFrame.minX + StickyLayoutGeometry.edgeMargin + 6, y: 1200, width: 232, height: 196),
            startFrame: CGRect(x: 1700, y: 500, width: 232, height: 196),
            bounds: secondaryScreen.visibleFrame,
            otherFrames: [],
            isCollapsed: false,
            snapEnabled: true,
            optionBypass: false
        )
        check(secondaryDrop.didMove
              && secondaryDrop.didSnap
              && secondaryDrop.frame.origin.x == secondaryScreen.visibleFrame.minX + StickyLayoutGeometry.edgeMargin
              && secondaryDrop.frame.maxY == secondaryScreen.visibleFrame.maxY,
              "settledDropFrame clamps and snaps cleanly within secondary display visibleFrame")

        // StickyLayoutGeometry.resizedFrame: dragging down increases height, dragging up shrinks, dragging right widens, top-left stays anchored.
        let resizeStart = CGRect(x: 400, y: 400, width: 240, height: 200)
        let draggedDown = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: 0, height: -60),
            bounds: screenBounds
        )
        check(draggedDown.height == 260 && draggedDown.maxY == resizeStart.maxY && draggedDown.minY == 340,
              "dragging sticky resize handle downward increases height while anchoring top edge")
        let draggedUp = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: 0, height: 50),
            bounds: screenBounds
        )
        check(draggedUp.height == 150 && draggedUp.maxY == resizeStart.maxY && draggedUp.minY == 450,
              "dragging sticky resize handle upward decreases height while anchoring top edge")
        let draggedRight = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: 80, height: 0),
            bounds: screenBounds
        )
        check(draggedRight.width == 320 && draggedRight.minX == resizeStart.minX,
              "dragging sticky resize handle right widens while anchoring left edge")
        let draggedPastLimits = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: -500, height: -1500),
            bounds: screenBounds
        )
        check(draggedPastLimits.width == StickyLayoutGeometry.minWidth
              && draggedPastLimits.height == min(StickyLayoutGeometry.maxHeight, resizeStart.maxY - screenBounds.minY)
              && draggedPastLimits.minX == resizeStart.minX
              && draggedPastLimits.maxY == resizeStart.maxY,
              "sticky resize clamps safely to minWidth/maxHeight/bounds without drifting top-left")

        // StickyLayoutGeometry.resizedFrame multi-edge support (.left, .right, .bottom, .bottomLeft).
        let leftExpanded = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: -70, height: -40),
            edge: .left,
            bounds: screenBounds
        )
        check(leftExpanded.width == 310
              && leftExpanded.maxX == resizeStart.maxX
              && leftExpanded.height == resizeStart.height
              && leftExpanded.maxY == resizeStart.maxY,
              "left-edge resize widens while anchoring right and top edges and ignoring vertical delta")

        let leftClampedMin = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: 500, height: 0),
            edge: .left,
            bounds: screenBounds
        )
        check(leftClampedMin.width == StickyLayoutGeometry.minWidth
              && leftClampedMin.maxX == resizeStart.maxX,
              "left-edge resize clamps to minWidth while keeping maxX anchored")

        let leftClampedBounds = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: -600, height: 0),
            edge: .left,
            bounds: screenBounds
        )
        check(leftClampedBounds.minX == screenBounds.minX
              && leftClampedBounds.maxX == resizeStart.maxX
              && leftClampedBounds.width == min(StickyLayoutGeometry.maxWidth, resizeStart.maxX - screenBounds.minX),
              "left-edge resize clamps to bounds.minX while keeping maxX anchored")

        let rightEdge = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: 65, height: -90),
            edge: .right,
            bounds: screenBounds
        )
        check(rightEdge.width == 305
              && rightEdge.minX == resizeStart.minX
              && rightEdge.height == resizeStart.height
              && rightEdge.maxY == resizeStart.maxY,
              "right-edge resize widens while anchoring left edge and ignoring vertical delta")

        let bottomEdge = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: 90, height: -55),
            edge: .bottom,
            bounds: screenBounds
        )
        check(bottomEdge.height == 255
              && bottomEdge.maxY == resizeStart.maxY
              && bottomEdge.minX == resizeStart.minX
              && bottomEdge.width == resizeStart.width,
              "bottom-edge resize changes height while anchoring top edge and ignoring horizontal delta")

        let bottomLeft = StickyLayoutGeometry.resizedFrame(
            from: resizeStart,
            screenDelta: CGSize(width: -50, height: -75),
            edge: .bottomLeft,
            bounds: screenBounds
        )
        check(bottomLeft.width == 290
              && bottomLeft.height == 275
              && bottomLeft.maxX == resizeStart.maxX
              && bottomLeft.maxY == resizeStart.maxY,
              "bottom-left corner resize adjusts width and height while anchoring top-right corner")

        // StickyPreset applies and matches cleanly.
        var presetTarget = StickySettings.default
        let frostedPreset = StickyPreset.presets.first { $0.id == "frosted-glass" }!
        frostedPreset.apply(to: &presetTarget)
        check(frostedPreset.matches(presetTarget),
              "applying a StickyPreset updates settings so matches(_:) returns true")
        presetTarget.opacity = 0.20
        check(!frostedPreset.matches(presetTarget),
              "modifying opacity after applying a preset no longer matches that preset")

        // PlannerStore.updateNotes records undo and trims whitespace.
        let notesStore = temporaryStore()
        let stickyEntry = Entry(title: "Chemistry Homework", kind: .task, notes: "Initial note", pinnedToDesktop: true)
        check(notesStore.save(stickyEntry, replacing: nil), "saving entry for inline sticky notes test succeeds")
        notesStore.updateNotes(stickyEntry.id, notes: "  Updated inline notes  \n")
        check(notesStore.entries.first(where: { $0.id == stickyEntry.id })?.notes == "Updated inline notes",
              "updateNotes trims and saves inline sticky notes")
        check(notesStore.undoLabel == "Edit notes of “\(stickyEntry.title)”",
              "updateNotes records a descriptive undo label")
        notesStore.undo()
        check(notesStore.entries.first(where: { $0.id == stickyEntry.id })?.notes == "Initial note",
              "undo restores previous sticky notes")

        // MARK: Corrupt files and cyclic attachments are rejected.

        let cycleStore = temporaryStore()
        let cycleJSON = """
        {
          "entries" : [
            {"id":"A","title":"A","kind":"task","date":"","time":"","minutes":0,
             "priority":"Normal","notes":"","done":false,"sample":false,"parentID":"B"},
            {"id":"B","title":"B","kind":"task","date":"","time":"","minutes":0,
             "priority":"Normal","notes":"","done":false,"sample":false,"parentID":"A"}
          ]
        }
        """
        try? Data(cycleJSON.utf8).write(to: cycleStore.storageURL)
        let cycle = PlannerStore(storageURL: cycleStore.storageURL, notifications: nil)
        check(cycle.message != nil, "a cyclic attachment graph is rejected")
        check(cycle.entries.isEmpty, "a cyclic planner file is not loaded")

        let corruptStore = temporaryStore()
        try? Data("not json".utf8).write(to: corruptStore.storageURL)
        let corrupt = PlannerStore(storageURL: corruptStore.storageURL, notifications: nil)
        check(corrupt.message != nil, "a corrupt planner file reports an error")
        check(!corrupt.save(Entry(title: "Should not save", kind: .task), replacing: nil),
              "a corrupt planner file is never overwritten")
        let preserved = (try? Data(contentsOf: corruptStore.storageURL))
            .map { $0 == Data("not json".utf8) } ?? false
        check(preserved, "the corrupt planner file is preserved untouched")

        // MARK: Auto-updater version comparison, manifest parsing, and checksum verification.

        let parsedBuildTag = AppVersion.parseTag("v1.10-b105")
        check(parsedBuildTag.shortVersion == "1.10" && parsedBuildTag.buildNumber == 105,
              "AppVersion.parseTag extracts shortVersion and buildNumber from vX.Y-bN tags")

        let parsedPlainTag = AppVersion.parseTag("V1.10")
        check(parsedPlainTag.shortVersion == "1.10" && parsedPlainTag.buildNumber == 0,
              "AppVersion.parseTag handles plain vX.Y tags")

        let vLocal = AppVersion(shortVersion: "1.10", buildNumber: 11, commitSHA: nil)
        let vCI = AppVersion(shortVersion: "1.10", buildNumber: 101, commitSHA: "abc1234")
        let vCINewer = AppVersion(shortVersion: "1.10", buildNumber: 102, commitSHA: "def5678")
        check(vLocal.isOlder(than: vCI), "build 11 is older than CI build 101")
        check(!vCI.isOlder(than: vCI), "identical build numbers are not older")
        check(!vCINewer.isOlder(than: vCI), "newer build 102 is not older than 101")

        let v19 = AppVersion(shortVersion: "1.9", buildNumber: 0, commitSHA: nil)
        let v110 = AppVersion(shortVersion: "1.10", buildNumber: 0, commitSHA: nil)
        let v20 = AppVersion(shortVersion: "2.0", buildNumber: 0, commitSHA: nil)
        check(v19.isOlder(than: v110), "numeric shortVersion comparison treats 1.9 < 1.10")
        check(v110.isOlder(than: v20), "numeric shortVersion comparison treats 1.10 < 2.0")
        check(!v110.isOlder(than: v19), "numeric shortVersion comparison treats 1.10 > 1.9")

        let releaseJSON = """
        {
          "tag_name": "v1.10-b105",
          "name": "Memo v1.10 (build 105)",
          "body": "Release notes from GitHub",
          "html_url": "https://github.com/MDisdog/Memo/releases/tag/v1.10-b105",
          "published_at": "2026-12-15T11:30:00Z",
          "assets": [
            {
              "name": "Memo-macos-arm64.zip",
              "browser_download_url": "https://github.com/MDisdog/Memo/releases/download/v1.10-b105/Memo-macos-arm64.zip",
              "size": 2500000
            },
            {
              "name": "update-manifest.json",
              "browser_download_url": "https://github.com/MDisdog/Memo/releases/download/v1.10-b105/update-manifest.json",
              "size": 320
            }
          ]
        }
        """
        let decodedRelease = try? JSONDecoder().decode(GitHubRelease.self, from: Data(releaseJSON.utf8))
        check(decodedRelease != nil, "GitHubRelease decodes release metadata and assets")

        let samplePayload = Data("memo-release-archive-bytes".utf8)
        let sampleSHA = AppUpdaterLogic.sha256Hex(of: samplePayload)
        let manifest = UpdateManifest(
            shortVersion: "1.10",
            buildNumber: 105,
            commitSHA: "abc1234",
            assetName: "Memo-macos-arm64.zip",
            sha256: sampleSHA,
            publishedAt: "2026-12-15T11:30:00Z",
            notes: "Manifest release notes"
        )
        if let decodedRelease {
            let updateFromManifest = AppUpdaterLogic.resolveAvailableUpdate(
                release: decodedRelease,
                manifest: manifest,
                current: vLocal
            )
            check(updateFromManifest?.version.buildNumber == 105
                  && updateFromManifest?.sha256 == sampleSHA
                  && updateFromManifest?.notes == "Manifest release notes",
                  "resolveAvailableUpdate prefers manifest metadata when present")

            let updateFromTag = AppUpdaterLogic.resolveAvailableUpdate(
                release: decodedRelease,
                manifest: nil,
                current: vLocal
            )
            check(updateFromTag?.version.buildNumber == 105
                  && updateFromTag?.sha256 == nil
                  && updateFromTag?.notes == "Release notes from GitHub",
                  "resolveAvailableUpdate falls back to release tag when manifest is absent")

            let sameVersion = AppVersion(shortVersion: "1.10", buildNumber: 105, commitSHA: "abc1234")
            check(AppUpdaterLogic.resolveAvailableUpdate(release: decodedRelease, manifest: manifest, current: sameVersion) == nil,
                  "resolveAvailableUpdate returns nil when already up to date")
        }

        let shaTempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("MemoSHA-\(UUID().uuidString).bin")
        try? samplePayload.write(to: shaTempURL)
        let validSHA = (try? AppUpdaterLogic.verifySHA256(fileURL: shaTempURL, expectedHex: sampleSHA.uppercased())) ?? false
        let badSHA = (try? AppUpdaterLogic.verifySHA256(fileURL: shaTempURL, expectedHex: String(repeating: "0", count: 64))) ?? true
        try? FileManager.default.removeItem(at: shaTempURL)
        check(validSHA, "verifySHA256 accepts matching archive digest")
        check(!badSHA, "verifySHA256 rejects mismatched archive digest")

        // MARK: BubbleOpticsRenderer — 3D liquid-glass sphere synthesis & caching
        check(BubbleOpticsSpec.bucketedPixelSize(diameter: 74, scale: 2.0) == 160,
              "bucketedPixelSize quantizes small Retina bubbles into the 160 px bucket")
        check(BubbleOpticsSpec.bucketedPixelSize(diameter: 120, scale: 2.0) == 288,
              "bucketedPixelSize quantizes standard Retina bubbles into the 288 px bucket")
        check(BubbleOpticsSpec.bucketedPixelSize(diameter: 300, scale: 2.0) == 448,
              "bucketedPixelSize caps large bubbles at the 448 px bucket")

        let clearOpticsSpec = BubbleOpticsSpec(
            diameter: 104,
            displayScale: 1.0,
            colorHex: "#ffffff",
            opacity: 0.20,
            isHighlighted: false,
            reduceTransparency: false
        )
        check(clearOpticsSpec.colorHex == "#FFFFFF",
              "BubbleOpticsSpec normalizes hex color for cache deduplication")

        let clearSize = clearOpticsSpec.pixelSize
        let clearBuf = BubbleOpticsRenderer.renderBuffer(for: clearOpticsSpec)
        check(clearBuf.count == clearSize * clearSize * 4,
              "renderBuffer returns exact RGBA8 byte count")

        let topLeftCorner = (clearBuf[0], clearBuf[1], clearBuf[2], clearBuf[3])
        check(topLeftCorner == (0, 0, 0, 0),
              "pixels outside the sphere silhouette are strictly transparent")

        var premultValid = true
        for pxIdx in stride(from: 0, to: clearBuf.count, by: 4) {
            let a = clearBuf[pxIdx + 3]
            if clearBuf[pxIdx] > a || clearBuf[pxIdx + 1] > a || clearBuf[pxIdx + 2] > a {
                premultValid = false
                break
            }
        }
        check(premultValid, "every rendered pixel obeys premultiplied alpha invariant (RGB <= A)")

        func pixelAlpha(_ buf: [UInt8], size: Int, u: Double, v: Double) -> UInt8 {
            let px = min(max(Int(((u + 1.0) * 0.5 * Double(size)).rounded(.down)), 0), size - 1)
            let py = min(max(Int(((1.0 - v) * 0.5 * Double(size)).rounded(.down)), 0), size - 1)
            return buf[(py * size + px) * 4 + 3]
        }

        let centerAlpha = pixelAlpha(clearBuf, size: clearSize, u: 0.0, v: 0.0)
        let limbAlpha = pixelAlpha(clearBuf, size: clearSize, u: 0.61, v: -0.76)
        check(centerAlpha < 45 && limbAlpha > centerAlpha * 2,
              "Liquid Clear sphere keeps center crystal-clear while concentrating Fresnel/caustic energy near the limb")

        let highSpec = BubbleOpticsSpec(
            diameter: 104,
            displayScale: 1.0,
            colorHex: "#5AC8FA",
            opacity: 0.25,
            isHighlighted: false,
            reduceTransparency: true
        )
        let highBuf = BubbleOpticsRenderer.renderBuffer(for: highSpec)
        let reduceCenterAlpha = pixelAlpha(highBuf, size: highSpec.pixelSize, u: 0.0, v: 0.0)
        check(reduceCenterAlpha >= 220,
              "reduceTransparency mode renders a high-opacity sculptural sphere")

        let img1 = BubbleOpticsRenderer.image(for: clearOpticsSpec)
        let img2 = BubbleOpticsRenderer.image(for: clearOpticsSpec)
        check(img1 != nil && img1 === img2,
              "BubbleOpticsRenderer caches synthesized CGImages by normalized BubbleOpticsSpec")

        // MARK: BubbleDisplayFields defaults, round-trip, & legacy JSON compatibility
        let defaultFields = BubbleDisplayFields.default
        check(!defaultFields.showSubject && !defaultFields.showDueDate && !defaultFields.showPriority && !defaultFields.showTags,
              "BubbleDisplayFields defaults all optional fields to false for title-only bubbles")
        check(BubbleSettings.default.bubbleDisplay == defaultFields,
              "BubbleSettings.default uses title-only BubbleDisplayFields")

        var customFieldSettings = BubbleSettings()
        customFieldSettings.bubbleDisplay = BubbleDisplayFields(showSubject: true, showDueDate: true, showPriority: false, showTags: true)
        let encodedFields = try! JSONEncoder().encode(customFieldSettings)
        let decodedFields = try! JSONDecoder().decode(BubbleSettings.self, from: encodedFields)
        check(decodedFields.bubbleDisplay == customFieldSettings.bubbleDisplay,
              "BubbleDisplayFields round-trips cleanly inside BubbleSettings JSON")

        let legacyBubbleDisplay = try! JSONDecoder().decode(BubbleSettings.self, from: Data("{}".utf8))
        check(legacyBubbleDisplay.bubbleDisplay == BubbleDisplayFields.default,
              "legacy BubbleSettings JSON defaults bubbleDisplay to title-only")

        // MARK: BubbleCardPlacement geometry
        let placementBounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let cardSize = CGSize(width: 264, height: 180)
        let rightFrame = BubbleCardPlacement.cardFrame(
            bubbleCenter: CGPoint(x: 400, y: 400),
            bubbleRadius: 50,
            cardSize: cardSize,
            bounds: placementBounds
        )
        check(rightFrame.minX > 450 && placementBounds.contains(rightFrame),
              "BubbleCardPlacement places card to the right of centered bubble within bounds")

        let flippedLeftFrame = BubbleCardPlacement.cardFrame(
            bubbleCenter: CGPoint(x: 1120, y: 400),
            bubbleRadius: 50,
            cardSize: cardSize,
            bounds: placementBounds
        )
        check(flippedLeftFrame.maxX < 1070 && placementBounds.contains(flippedLeftFrame),
              "BubbleCardPlacement flips card to the left near the right screen edge")

        let topClampedFrame = BubbleCardPlacement.cardFrame(
            bubbleCenter: CGPoint(x: 500, y: 780),
            bubbleRadius: 50,
            cardSize: cardSize,
            bounds: placementBounds
        )
        let bottomClampedFrame = BubbleCardPlacement.cardFrame(
            bubbleCenter: CGPoint(x: 500, y: 20),
            bubbleRadius: 50,
            cardSize: cardSize,
            bounds: placementBounds
        )
        check(topClampedFrame.maxY <= placementBounds.maxY - 12.0 + 0.01
              && bottomClampedFrame.minY >= placementBounds.minY + 12.0 - 0.01,
              "BubbleCardPlacement clamps vertical card coordinates inside screen margins")

        // MARK: BubblePhysicsWorld.setLocked behavior
        let lockStartPos = CGPoint(x: 600, y: 400)
        var lockWorld = BubblePhysicsWorld(bodies: [
            bubble("locked", x: lockStartPos.x, y: lockStartPos.y, radius: 44),
            bubble("rammer", x: 450, y: 400, radius: 44, velocity: CGVector(dx: 420, dy: 0))
        ])
        lockWorld.setLocked(id: "locked", locked: true)
        for _ in 0..<20 {
            lockWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: cohesionSettings, gravity: CGVector(dx: 0, dy: -0.6))
        }
        let lockedAfter = lockWorld.body(id: "locked")!
        let rammerAfter = lockWorld.body(id: "rammer")!
        check(hypot(lockedAfter.position.x - lockStartPos.x, lockedAfter.position.y - lockStartPos.y) < 0.01
              && lockedAfter.speed == 0,
              "locked bubble remains fixed under gravity and high-speed collision")
        check(rammerAfter.velocity.dx < -100,
              "striker rebounds cleanly off a locked bubble")

        var lockIdleWorld = BubblePhysicsWorld(bodies: [
            bubble("lockedOnly", x: 600, y: 400, radius: 44)
        ])
        let gravityCohesionSettings = BubbleSettings.default
        lockIdleWorld.setLocked(id: "lockedOnly", locked: true)
        check(lockIdleWorld.isIdle(settings: gravityCohesionSettings, gravity: CGVector(dx: 0, dy: -0.5)),
              "stationary locked bubble allows isIdle to return true even under gravity")
        lockIdleWorld.setLocked(id: "lockedOnly", locked: false)
        for _ in 0..<10 {
            lockIdleWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: gravityCohesionSettings, gravity: CGVector(dx: 0, dy: -0.5))
        }
        check(lockIdleWorld.body(id: "lockedOnly")!.position.y < 395,
              "unlocking a bubble resumes normal gravity motion")

        // MARK: Basketball-bounce elastic compression & underdamped rebound
        var basketWorld = BubblePhysicsWorld(bodies: [
            bubble("bball", x: 1200 - 40 - 1, y: 400, radius: 40, velocity: CGVector(dx: 450, dy: 0))
        ])
        basketWorld.step(dt: 1.0 / 120.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        let afterWallHit = basketWorld.body(id: "bball")!
        check(afterWallHit.impactSquish > 0.15
              && afterWallHit.impactNormal.dx > 0.9
              && afterWallHit.impactSquishVelocity > 1.0,
              "basketball impact sets positive impactSquish, outward impactNormal, and spring velocity")

        var sawNegativeRebound = false
        for _ in 0..<25 {
            basketWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
            if basketWorld.body(id: "bball")!.impactSquish < -0.01 {
                sawNegativeRebound = true
            }
        }
        check(sawNegativeRebound,
              "underdamped impact spring oscillates past spherical into slight rebound elongation")

        for _ in 0..<60 {
            basketWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        }
        check(basketWorld.body(id: "bball")!.impactSquish == 0 && basketWorld.body(id: "bball")!.impactSquishVelocity == 0,
              "basketball impact spring damps cleanly to zero at rest")

        var gentleWorld = BubblePhysicsWorld(bodies: [
            bubble("gentle", x: 1200 - 40 - 1, y: 400, radius: 40, velocity: CGVector(dx: 55, dy: 0))
        ])
        gentleWorld.step(dt: 1.0 / 60.0, bounds: screen, settings: flatSettings, gravity: noGravity)
        check(gentleWorld.body(id: "gentle")!.impactSquish > 0.02,
              "gentle impacts (~55 pt/s) still produce subtle elastic compression")

        // MARK: Realistic Plateau cohesion geometry
        let equalA = BubbleBody(
            id: "eqA",
            position: CGPoint(x: 400, y: 400),
            radius: 50,
            neighborContacts: [
                BubbleNeighborContact(partnerID: "eqB", normal: CGVector(dx: 1, dy: 0), gap: 0, strength: 1.0, partnerRadius: 50)
            ]
        )
        let equalB = BubbleBody(
            id: "eqB",
            position: CGPoint(x: 500, y: 400),
            radius: 50,
            neighborContacts: [
                BubbleNeighborContact(partnerID: "eqA", normal: CGVector(dx: -1, dy: 0), gap: 0, strength: 1.0, partnerRadius: 50)
            ]
        )
        let equalLayout = BubbleCohesionGeometry.computeLayout(
            bodies: [equalA, equalB],
            bounds: screen,
            cohesionEnabled: true
        )
        let equalPair = equalLayout.pairMenisci.first!
        check(abs(equalPair.laplaceSag) < 1e-4 && equalPair.chordHalfWidth > 0.45 * 50 && equalPair.filletArc < 0.12,
              "equal bubbles form a flat Plateau septum (laplaceSag=0, chord>0.45R, tight filletArc)")

        let smallA = BubbleBody(
            id: "aSmall",
            position: CGPoint(x: 400, y: 400),
            radius: 36,
            neighborContacts: [
                BubbleNeighborContact(partnerID: "bLarge", normal: CGVector(dx: 1, dy: 0), gap: 0, strength: 1.0, partnerRadius: 60)
            ]
        )
        let largeB = BubbleBody(
            id: "bLarge",
            position: CGPoint(x: 496, y: 400),
            radius: 60,
            neighborContacts: [
                BubbleNeighborContact(partnerID: "aSmall", normal: CGVector(dx: -1, dy: 0), gap: 0, strength: 1.0, partnerRadius: 36)
            ]
        )
        let unequalLayout = BubbleCohesionGeometry.computeLayout(
            bodies: [smallA, largeB],
            bounds: screen,
            cohesionEnabled: true
        )
        let unequalPair = unequalLayout.pairMenisci.first!
        check(unequalPair.idA == "aSmall" && unequalPair.laplaceSag > 0 && unequalPair.filletArc < 0.12,
              "unequal bubbles bow septum from smaller high-pressure bubble into larger bubble per Young-Laplace")

        // MARK: Star Mode — Celestial Mass Hierarchy, Newtonian Gravity, Orbits & Renderer

        // 1. DesktopDisplayMode.stars & StarSettings round-trip and legacy default fallback.
        var starSettings = BubbleSettings.default
        starSettings.displayMode = .stars
        starSettings.star.gravityScale = 1.65
        starSettings.star.orbitSpacingScale = 1.25
        starSettings.star.showOrbitTrails = false
        starSettings.star.showCelestialClass = true
        starSettings.star.baseBodyDiameter = 98.0
        starSettings.star.orbitTrailLength = 120
        let encodedStarSettings = try! JSONEncoder().encode(starSettings)
        let decodedStarSettings = try! JSONDecoder().decode(BubbleSettings.self, from: encodedStarSettings).clamped
        check(decodedStarSettings.displayMode == .stars
              && abs(decodedStarSettings.star.gravityScale - 1.65) < 1e-6
              && abs(decodedStarSettings.star.orbitSpacingScale - 1.25) < 1e-6
              && decodedStarSettings.star.showOrbitTrails == false
              && decodedStarSettings.star.showCelestialClass == true
              && abs(decodedStarSettings.star.baseBodyDiameter - 98.0) < 1e-6
              && decodedStarSettings.star.orbitTrailLength == 120,
              "DesktopDisplayMode.stars and StarSettings round-trip cleanly through JSON")

        var outOfRangeStar = StarSettings.default
        outOfRangeStar.orbitSpacingScale = 9.0
        check(abs(outOfRangeStar.clamped.orbitSpacingScale - StarSettings.orbitSpacingScaleRange.upperBound) < 1e-6,
              "StarSettings.orbitSpacingScale clamps safely to valid range")

        let legacyNoStarSettings = try? JSONDecoder().decode(
            BubbleSettings.self,
            from: Data("{\"bubblesEnabled\":true}".utf8)
        )
        check(legacyNoStarSettings?.star == .default,
              "legacy BubbleSettings JSON without star defaults to StarSettings.default")

        // 2. Entry.celestialType persistence & invalid-string validation.
        let starStore = temporaryStore()
        let blackHoleTask = Entry(title: "Thesis Final", kind: .exam, date: DateText.day(.now), priority: .high, pinnedToDesktop: true, celestialType: CelestialBodyType.blackHole.rawValue)
        check(starStore.save(blackHoleTask, replacing: nil), "saving entry with valid celestialType succeeds")
        let reloadedStarStore = PlannerStore(storageURL: starStore.storageURL)
        check(reloadedStarStore.entries.first?.resolvedCelestialOverride == .blackHole,
              "celestialType persists and reloads cleanly from Planner.json")

        starStore.setCelestialType(blackHoleTask.id, type: .nebula)
        check(starStore.entries.first?.resolvedCelestialOverride == .nebula,
              "setCelestialType updates override with undo support")
        starStore.undo()
        check(starStore.entries.first?.resolvedCelestialOverride == .blackHole,
              "undo restores previous celestialType override")

        let invalidCelestialURL = starStore.storageURL.deletingLastPathComponent().appending(path: "bad-celestial.json")
        let badCelestialJSON = """
        { "entries": [{ "id": "bad1", "title": "Oops", "celestialType": "deathStar" }] }
        """
        try! Data(badCelestialJSON.utf8).write(to: invalidCelestialURL)
        let badCelestialStore = PlannerStore(storageURL: invalidCelestialURL)
        check(badCelestialStore.message != nil && badCelestialStore.entries.isEmpty,
              "PlannerStore rejects invalid celestialType raw values")

        // 3. Strictly monotonic real-world & simulation mass order across all 13 celestial types.
        let allCelestial = CelestialBodyType.allCases
        var strictlyAscendingMass = allCelestial.count == 13
        for idx in 1..<allCelestial.count {
            if allCelestial[idx].realWorldMassSolar <= allCelestial[idx - 1].realWorldMassSolar
                || allCelestial[idx].baseSimulationMass <= allCelestial[idx - 1].baseSimulationMass {
                strictlyAscendingMass = false
            }
        }
        check(strictlyAscendingMass,
              "all 13 celestial body types are ordered strictly by ascending real-world and simulation mass")

        // 4. CelestialMassResolver maps higher importance + closer due date to heavier celestial classes.
        let refNow = DateText.parseDay("2026-12-19")!
        let distantLow = Entry(title: "Read someday", kind: .study, date: "2027-02-20", priority: .normal)
        let midTask = Entry(title: "Lab report", kind: .task, date: "2026-12-23", priority: .normal)
        let urgentExam = Entry(title: "Final Exam", kind: .exam, date: "2026-12-18", priority: .high, tags: ["Summative"])
        let mLow = CelestialMassResolver.resolvedMass(for: distantLow, now: refNow)
        let mMid = CelestialMassResolver.resolvedMass(for: midTask, now: refNow)
        let mHigh = CelestialMassResolver.resolvedMass(for: urgentExam, now: refNow)
        check(mLow < mMid && mMid < mHigh,
              "CelestialMassResolver assigns heavier mass to more important and nearer-due tasks")
        check(CelestialMassResolver.autoType(for: distantLow, now: refNow).realWorldMassSolar
              < CelestialMassResolver.autoType(for: urgentExam, now: refNow).realWorldMassSolar,
              "autoType assigns a higher-mass celestial class to an overdue high-priority exam than a distant study session")

        // 5. Newton's 3rd Law: exact equal-and-opposite gravitational force (m1*a1 + m2*a2 == 0).
        let starBounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        var pairWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "sun", position: CGPoint(x: 720, y: 450), mass: 320, radius: 48, celestialType: .blackHole),
            StarBody(id: "earth", position: CGPoint(x: 980, y: 450), mass: 4, radius: 28, celestialType: .rockyPlanet)
        ])
        let accPair = pairWorld.computeAccelerations(positions: pairWorld.bodies.map(\.position), gravityScale: 1.0)
        let f1x = pairWorld.bodies[0].mass * accPair[0].dx
        let f2x = pairWorld.bodies[1].mass * accPair[1].dx
        let f1y = pairWorld.bodies[0].mass * accPair[0].dy
        let f2y = pairWorld.bodies[1].mass * accPair[1].dy
        check(accPair[0].dx > 0 && accPair[1].dx < 0 && abs(f1x + f2x) < 1e-4 && abs(f1y + f2y) < 1e-4,
              "Newtonian gravity obeys Newton's 3rd law with equal and opposite attraction")

        // 6. Keplerian orbit stability & zero net momentum from arrangeInStableOrbits (pure symplectic, tidal=0).
        pairWorld.arrangeInStableOrbits(bounds: starBounds, gravityScale: 1.0, enforceHierarchy: false)
        let initMomentum = pairWorld.totalLinearMomentum
        check(hypot(initMomentum.dx, initMomentum.dy) < 1e-3,
              "arrangeInStableOrbits sets zero net linear momentum")

        let initEnergy = pairWorld.totalMechanicalEnergy(gravityScale: 1.0)
        let initRelVec = CGPoint(
            x: pairWorld.bodies[1].position.x - pairWorld.bodies[0].position.x,
            y: pairWorld.bodies[1].position.y - pairWorld.bodies[0].position.y
        )
        var prevAngle = atan2(initRelVec.y, initRelVec.x)
        var totalSweep: CGFloat = 0
        var maxEnergyDrift: CGFloat = 0
        var allFiniteInside = true
        var pureOrbitSettings = StarSettings.default
        pureOrbitSettings.tidalCircularization = 0.0
        for _ in 0..<420 { // 3.5 seconds at 120 Hz
            pairWorld.step(dt: 1.0 / 120.0, bounds: starBounds, settings: pureOrbitSettings)
            let b0 = pairWorld.bodies[0]
            let b1 = pairWorld.bodies[1]
            if !b0.position.x.isFinite || !b0.position.y.isFinite
                || !b1.position.x.isFinite || !b1.position.y.isFinite
                || !starBounds.contains(b0.position) || !starBounds.contains(b1.position) {
                allFiniteInside = false
            }
            let curAngle = atan2(b1.position.y - b0.position.y, b1.position.x - b0.position.x)
            var delta = curAngle - prevAngle
            while delta > .pi { delta -= 2 * .pi }
            while delta < -.pi { delta += 2 * .pi }
            totalSweep += delta
            prevAngle = curAngle

            let eNow = pairWorld.totalMechanicalEnergy(gravityScale: 1.0)
            let drift = abs(eNow - initEnergy) / max(abs(initEnergy), 1.0)
            maxEnergyDrift = max(maxEnergyDrift, drift)
        }
        check(allFiniteInside && abs(totalSweep) > 1.1 && maxEnergyDrift < 0.02,
              "lighter body orbits heavier body smoothly over 3.5 s with tight symplectic energy conservation (sweep=\(String(format: "%.2f", totalSweep)) rad, drift=\(String(format: "%.4f", maxEnergyDrift)))")

        // 6b. 10-body system with Stability Triad (hierarchical mass + soft halo + tidal circularization) stays serene over 6 s.
        let wideBounds = CGRect(x: 0, y: 0, width: 1440, height: 840)
        let tenBodyTypes: [CelestialBodyType] = [
            .redGiant, .redGiant, .neutronStar, .neutronStar, .mainSequenceStar,
            .whiteDwarf, .whiteDwarf, .gasGiant, .rockyPlanet, .comet
        ]
        var tenWorld = StarPhysicsWorld(
            bodies: tenBodyTypes.enumerated().map { idx, t in
                StarBody(
                    id: "body-\(idx)",
                    position: CGPoint(x: 720, y: 420),
                    mass: t.baseSimulationMass,
                    radius: max(20, 28 * t.visualRadiusScale),
                    celestialType: t
                )
            }
        )
        tenWorld.arrangeInStableOrbits(bounds: wideBounds, gravityScale: 1.0, spacingScale: 1.0, enforceHierarchy: true)
        let primaryMassRatio = (tenWorld.bodies[0].mass + tenWorld.bodies[1].mass) / max(tenWorld.bodies[2].mass, 0.01)
        var minPairGap: CGFloat = .infinity
        for i in 0..<(tenWorld.bodies.count - 1) {
            for j in (i + 1)..<tenWorld.bodies.count {
                let a = tenWorld.bodies[i]
                let b = tenWorld.bodies[j]
                let gap = hypot(b.position.x - a.position.x, b.position.y - a.position.y) - (a.radius + b.radius)
                minPairGap = min(minPairGap, gap)
            }
        }
        let tenMomentum = tenWorld.totalLinearMomentum
        var tenAllValid = true
        let stableSettings = StarSettings.default
        let initSatAngles = tenWorld.bodies.dropFirst(2).map { b in
            atan2(b.position.y - wideBounds.midY, b.position.x - wideBounds.midX)
        }
        for _ in 0..<720 { // 6.0 s
            tenWorld.step(dt: 1.0 / 120.0, bounds: wideBounds, settings: stableSettings)
            for b in tenWorld.bodies {
                if !b.position.x.isFinite || !b.position.y.isFinite || !wideBounds.contains(b.position) {
                    tenAllValid = false
                }
            }
        }
        let tenBaryX = (tenWorld.bodies[0].position.x + tenWorld.bodies[1].position.x) * 0.5
        let tenBaryY = (tenWorld.bodies[0].position.y + tenWorld.bodies[1].position.y) * 0.5
        let baryDrift = hypot(tenBaryX - wideBounds.midX, tenBaryY - wideBounds.midY)
        let movedAnySat = zip(initSatAngles, tenWorld.bodies.dropFirst(2)).contains { startA, b in
            let endA = atan2(b.position.y - wideBounds.midY, b.position.x - wideBounds.midX)
            return abs(endA - startA) > 0.35
        }
        check(tenWorld.bodies[0].isPrimary && tenWorld.bodies[1].isPrimary
              && primaryMassRatio > 100.0 && minPairGap > 15.0 && hypot(tenMomentum.dx, tenMomentum.dy) < 1e-2
              && tenAllValid && baryDrift < 15.0 && movedAnySat,
              "10-body system with binary red-giant core stays calm & centered over 6 s (ratio=\(Int(primaryMassRatio))x, minGap=\(Int(minPairGap))pt, baryDrift=\(Int(baryDrift))pt)")

        // 6c. Multi-System grouping, settings round-trip, zero inter-system gravity & rigid whole-system dragging.
        var multiSettings = StarSettings.default
        multiSettings.multiSystemEnabled = true
        multiSettings.systemGrouping = .dueDate
        multiSettings.tidalCircularization = 0.85
        let encodedMulti = try! JSONEncoder().encode(multiSettings)
        let decodedMulti = try! JSONDecoder().decode(StarSettings.self, from: encodedMulti).clamped
        check(decodedMulti.multiSystemEnabled == true
              && decodedMulti.systemGrouping == .dueDate
              && abs(decodedMulti.tidalCircularization - 0.85) < 1e-6,
              "StarSettings multi-system and tidalCircularization fields round-trip cleanly")

        let physicsEntry = Entry(title: "Mechanics", kind: .exam, subject: "Physics", date: "2026-12-20", priority: .high, tags: ["Summative"])
        let emptySubjectEntry = Entry(title: "Misc", kind: .task, subject: "", date: "", priority: .normal)
        check(StarSystemGrouping.subject.group(for: physicsEntry).title == "Physics"
              && StarSystemGrouping.subject.group(for: emptySubjectEntry).title == "General"
              && StarSystemGrouping.priority.group(for: physicsEntry).title == "High Priority"
              && StarSystemGrouping.priority.group(for: emptySubjectEntry).title == "Normal Priority"
              && StarSystemGrouping.tag.group(for: physicsEntry).title == "Summative"
              && StarSystemGrouping.tag.group(for: emptySubjectEntry).title == "Untagged"
              && StarSystemGrouping.dueDate.group(for: physicsEntry, now: refNow).title == "Next 3 Days"
              && StarSystemGrouping.dueDate.group(for: emptySubjectEntry, now: refNow).title == "No Due Date",
              "StarSystemGrouping partitions entries accurately across subject, priority, tag, and dueDate")

        var isolatedWorld = StarPhysicsWorld(
            bodies: [
                StarBody(id: "a1", systemID: "sysA", position: CGPoint(x: 300, y: 420), mass: 300, radius: 30, celestialType: .blackHole, trail: [CGPoint(x: 290, y: 420)]),
                StarBody(id: "b1", systemID: "sysB", position: CGPoint(x: 310, y: 420), mass: 300, radius: 30, celestialType: .redGiant, trail: [CGPoint(x: 320, y: 420)])
            ],
            systems: [
                StarSystemRegion(id: "sysA", title: "A", center: CGPoint(x: 300, y: 420), radiusX: 200, radiusY: 200, accentHex: "#FFA63B"),
                StarSystemRegion(id: "sysB", title: "B", center: CGPoint(x: 310, y: 420), radiusX: 200, radiusY: 200, accentHex: "#FF5733")
            ]
        )
        let isoAcc = isolatedWorld.computeAccelerations(positions: isolatedWorld.bodies.map(\.position), gravityScale: 1.0)
        check(isoAcc[0] == .zero && isoAcc[1] == .zero,
              "distinct star systems exert literally zero gravitational force on each other")

        var isoNoTidal = StarSettings.default
        isoNoTidal.tidalCircularization = 0.0
        isolatedWorld.step(dt: 1.0 / 120.0, bounds: wideBounds, settings: isoNoTidal)
        check(isolatedWorld.bodies[0].position == CGPoint(x: 300, y: 420)
              && isolatedWorld.bodies[1].position == CGPoint(x: 310, y: 420),
              "overlapping bodies in different star systems do not collide or deflect")

        let dragApplied = isolatedWorld.translateSystem(id: "sysA", delta: CGVector(dx: 120, dy: -50), bounds: wideBounds)
        check(abs(dragApplied.dx - 120) < 1e-3 && abs(dragApplied.dy + 50) < 1e-3
              && isolatedWorld.bodies[0].position == CGPoint(x: 420, y: 370)
              && isolatedWorld.bodies[0].trail.first == CGPoint(x: 410, y: 370)
              && isolatedWorld.bodies[1].position == CGPoint(x: 310, y: 420),
              "translateSystem moves a star system and its trails rigidly without affecting other systems")

        // 6d. Visual hierarchy check: Red Dwarf < White Dwarf < Red Giant.
        check(CelestialBodyType.whiteDwarf.visualRadiusScale > CelestialBodyType.redDwarf.visualRadiusScale
              && CelestialBodyType.redGiant.visualRadiusScale > CelestialBodyType.whiteDwarf.visualRadiusScale,
              "visualRadiusScale obeys mass hierarchy (redDwarf < whiteDwarf < redGiant)")

        // 6e. Pure Newtonian Binary Star (K=2, tidal=0, enforceHierarchy=false).
        var binaryWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "binA", position: CGPoint(x: 720, y: 420), mass: 200, radius: 26, celestialType: .whiteDwarf),
            StarBody(id: "binB", position: CGPoint(x: 720, y: 420), mass: 200, radius: 26, celestialType: .whiteDwarf)
        ])
        binaryWorld.arrangeInStableOrbits(bounds: wideBounds, gravityScale: 1.0, spacingScale: 1.0, enforceHierarchy: false)
        let binE0 = binaryWorld.totalMechanicalEnergy(gravityScale: 1.0)
        var binPrevAngle = atan2(
            binaryWorld.bodies[1].position.y - binaryWorld.bodies[0].position.y,
            binaryWorld.bodies[1].position.x - binaryWorld.bodies[0].position.x
        )
        var binSweep: CGFloat = 0
        var binMaxDrift: CGFloat = 0
        for _ in 0..<420 { // 3.5 s
            binaryWorld.step(dt: 1.0 / 120.0, bounds: wideBounds, settings: pureOrbitSettings)
            let ang = atan2(
                binaryWorld.bodies[1].position.y - binaryWorld.bodies[0].position.y,
                binaryWorld.bodies[1].position.x - binaryWorld.bodies[0].position.x
            )
            var d = ang - binPrevAngle
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            binSweep += d
            binPrevAngle = ang
            let eNow = binaryWorld.totalMechanicalEnergy(gravityScale: 1.0)
            binMaxDrift = max(binMaxDrift, abs(eNow - binE0) / max(abs(binE0), 1.0))
        }
        check(binaryWorld.bodies.allSatisfy { $0.isPrimary && $0.coreCount == 2 }
              && abs(binSweep) > 1.0 && binMaxDrift < 0.01,
              "equal-mass binary stars orbit their shared barycenter cleanly (sweep=\(String(format: "%.2f", binSweep)) rad, drift=\(String(format: "%.5f", binMaxDrift)))")

        // 6f. Pure Newtonian Lagrange Equilateral Triple Star (K=3, tidal=0, enforceHierarchy=false).
        var tripleWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "triA", position: CGPoint(x: 720, y: 420), mass: 180, radius: 24, celestialType: .whiteDwarf),
            StarBody(id: "triB", position: CGPoint(x: 720, y: 420), mass: 180, radius: 24, celestialType: .whiteDwarf),
            StarBody(id: "triC", position: CGPoint(x: 720, y: 420), mass: 180, radius: 24, celestialType: .whiteDwarf)
        ])
        tripleWorld.arrangeInStableOrbits(bounds: wideBounds, gravityScale: 1.0, spacingScale: 1.0, enforceHierarchy: false)
        let triE0 = tripleWorld.totalMechanicalEnergy(gravityScale: 1.0)
        var triMaxDrift: CGFloat = 0
        for _ in 0..<420 { // 3.5 s
            tripleWorld.step(dt: 1.0 / 120.0, bounds: wideBounds, settings: pureOrbitSettings)
            let eNow = tripleWorld.totalMechanicalEnergy(gravityScale: 1.0)
            triMaxDrift = max(triMaxDrift, abs(eNow - triE0) / max(abs(triE0), 1.0))
        }
        let d01 = hypot(tripleWorld.bodies[1].position.x - tripleWorld.bodies[0].position.x, tripleWorld.bodies[1].position.y - tripleWorld.bodies[0].position.y)
        let d12 = hypot(tripleWorld.bodies[2].position.x - tripleWorld.bodies[1].position.x, tripleWorld.bodies[2].position.y - tripleWorld.bodies[1].position.y)
        let d20 = hypot(tripleWorld.bodies[0].position.x - tripleWorld.bodies[2].position.x, tripleWorld.bodies[0].position.y - tripleWorld.bodies[2].position.y)
        let avgSide = (d01 + d12 + d20) / 3.0
        let maxSideErr = max(abs(d01 - avgSide), abs(d12 - avgSide), abs(d20 - avgSide)) / max(avgSide, 1.0)
        check(tripleWorld.bodies.allSatisfy { $0.isPrimary && $0.coreCount == 3 }
              && maxSideErr < 0.02 && triMaxDrift < 0.01,
              "Lagrange triple stars maintain equilateral triangle symmetry (sideErr=\(String(format: "%.4f", maxSideErr)), drift=\(String(format: "%.5f", triMaxDrift)))")

        // 6g. Circumbinary Multi-Star System (2 equal-mass primaries + 3 lighter satellites, tidal=1.0, 6 s).
        var cbWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "cbP1", position: CGPoint(x: 720, y: 420), mass: 200, radius: 26, celestialType: .whiteDwarf),
            StarBody(id: "cbP2", position: CGPoint(x: 720, y: 420), mass: 200, radius: 26, celestialType: .whiteDwarf),
            StarBody(id: "cbS1", position: CGPoint(x: 720, y: 420), mass: 20, radius: 18, celestialType: .redDwarf),
            StarBody(id: "cbS2", position: CGPoint(x: 720, y: 420), mass: 18, radius: 18, celestialType: .redDwarf),
            StarBody(id: "cbS3", position: CGPoint(x: 720, y: 420), mass: 16, radius: 18, celestialType: .rockyPlanet)
        ])
        cbWorld.arrangeInStableOrbits(bounds: wideBounds, gravityScale: 1.0, spacingScale: 1.0, enforceHierarchy: true)
        var cbMinGap: CGFloat = .infinity
        for _ in 0..<720 { // 6.0 s
            cbWorld.step(dt: 1.0 / 120.0, bounds: wideBounds, settings: stableSettings)
            for i in 0..<(cbWorld.bodies.count - 1) {
                for j in (i + 1)..<cbWorld.bodies.count {
                    let a = cbWorld.bodies[i]
                    let b = cbWorld.bodies[j]
                    cbMinGap = min(cbMinGap, hypot(b.position.x - a.position.x, b.position.y - a.position.y) - (a.radius + b.radius))
                }
            }
        }
        let cbBary = CGPoint(
            x: (cbWorld.bodies[0].position.x + cbWorld.bodies[1].position.x) * 0.5,
            y: (cbWorld.bodies[0].position.y + cbWorld.bodies[1].position.y) * 0.5
        )
        let cbBaryDrift = hypot(cbBary.x - wideBounds.midX, cbBary.y - wideBounds.midY)
        let cbCoreMarked = cbWorld.bodies[0].isPrimary && cbWorld.bodies[1].isPrimary
            && cbWorld.bodies[0].coreCount == 2 && cbWorld.bodies[1].coreCount == 2
            && !cbWorld.bodies[2].isPrimary && !cbWorld.bodies[3].isPrimary && !cbWorld.bodies[4].isPrimary
        check(cbCoreMarked && cbBaryDrift < 10.0 && cbMinGap > 15.0,
              "circumbinary system keeps binary barycenter centered with non-overlapping outer satellites (baryDrift=\(Int(cbBaryDrift))pt, minGap=\(Int(cbMinGap))pt)")

        // 6h. Dense 12-body binary star system (matching user's live configuration) stays collision-free over 60 s.
        let denseBounds = CGRect(x: 0, y: 0, width: 1470, height: 860)
        let denseSpecs: [(id: String, type: CelestialBodyType, mass: CGFloat, radius: CGFloat)] = [
            ("d0", .redGiant, 82.3, 44.4),
            ("d1", .redGiant, 81.8, 44.3),
            ("d2", .neutronStar, 54.3, 32.3),
            ("d3", .neutronStar, 54.3, 32.3),
            ("d4", .whiteDwarf, 20.0, 30.8),
            ("d5", .whiteDwarf, 19.8, 30.6),
            ("d6", .whiteDwarf, 19.8, 30.6),
            ("d7", .whiteDwarf, 19.8, 30.6),
            ("d8", .whiteDwarf, 19.8, 30.6),
            ("d9", .whiteDwarf, 19.8, 30.6),
            ("d10", .redDwarf, 11.8, 25.8),
            ("d11", .redDwarf, 11.8, 25.7)
        ]
        var denseWorld = StarPhysicsWorld(
            bodies: denseSpecs.map { s in
                StarBody(id: s.id, position: CGPoint(x: denseBounds.midX, y: denseBounds.midY), mass: s.mass, rawMass: s.mass, radius: s.radius, celestialType: s.type)
            }
        )
        var denseSettings = StarSettings.default
        denseSettings.orbitSpacingScale = 1.1
        denseSettings.tidalCircularization = 1.0
        denseWorld.arrangeInStableOrbits(bounds: denseBounds, gravityScale: 1.0, spacingScale: 1.1, enforceHierarchy: true)
        let denseInitSatAngles = denseWorld.bodies.filter { !$0.isPrimary }.map { b in
            atan2(b.position.y - denseBounds.midY, b.position.x - denseBounds.midX)
        }
        var denseMinGap: CGFloat = .infinity
        for _ in 0..<7200 { // 60.0 s at 120 Hz
            denseWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: denseSettings)
            for i in 0..<(denseWorld.bodies.count - 1) {
                for j in (i + 1)..<denseWorld.bodies.count {
                    let a = denseWorld.bodies[i]
                    let b = denseWorld.bodies[j]
                    let gap = hypot(b.position.x - a.position.x, b.position.y - a.position.y) - (a.radius + b.radius)
                    denseMinGap = min(denseMinGap, gap)
                }
            }
        }
        let denseCore = denseWorld.bodies.filter(\.isPrimary)
        let denseBary = CGPoint(
            x: denseCore.reduce(CGFloat(0)) { $0 + $1.position.x } / CGFloat(max(1, denseCore.count)),
            y: denseCore.reduce(CGFloat(0)) { $0 + $1.position.y } / CGFloat(max(1, denseCore.count))
        )
        let denseBaryDrift = hypot(denseBary.x - denseBounds.midX, denseBary.y - denseBounds.midY)
        let denseMovedAllSats = zip(denseInitSatAngles, denseWorld.bodies.filter { !$0.isPrimary }).allSatisfy { startA, b in
            let endA = atan2(b.position.y - denseBounds.midY, b.position.x - denseBounds.midX)
            return abs(endA - startA) > 0.1
        }
        check(denseCore.count == 2 && denseCore.allSatisfy { $0.coreCount == 2 }
              && denseMinGap > 10.0 && denseBaryDrift < 12.0 && denseMovedAllSats,
              "12-body binary star system stays collision-free over 60 s (minGap=\(String(format: "%.1f", denseMinGap))pt, baryDrift=\(String(format: "%.1f", denseBaryDrift))pt)")

        // 6i. Triple (K=3) and Quartet (K=4) multi-star cores with 8 satellites stay collision-free over 30 s.
        for kCore in [3, 4] {
            var kBodies: [StarBody] = []
            for idx in 0..<kCore {
                kBodies.append(StarBody(id: "k\(kCore)-p\(idx)", position: CGPoint(x: denseBounds.midX, y: denseBounds.midY), mass: 80.0, radius: 34.0, celestialType: .redGiant))
            }
            for idx in 0..<8 {
                kBodies.append(StarBody(id: "k\(kCore)-s\(idx)", position: CGPoint(x: denseBounds.midX, y: denseBounds.midY), mass: 18.0 - CGFloat(idx), radius: 24.0, celestialType: .whiteDwarf))
            }
            var kWorld = StarPhysicsWorld(bodies: kBodies)
            kWorld.arrangeInStableOrbits(bounds: denseBounds, gravityScale: 1.0, spacingScale: 1.1, enforceHierarchy: true)
            var kMinGap: CGFloat = .infinity
            for _ in 0..<3600 { // 30.0 s at 120 Hz
                kWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: denseSettings)
                for i in 0..<(kWorld.bodies.count - 1) {
                    for j in (i + 1)..<kWorld.bodies.count {
                        let a = kWorld.bodies[i]
                        let b = kWorld.bodies[j]
                        let gap = hypot(b.position.x - a.position.x, b.position.y - a.position.y) - (a.radius + b.radius)
                        kMinGap = min(kMinGap, gap)
                    }
                }
            }
            let kPrimaries = kWorld.bodies.filter(\.isPrimary)
            let kBary = CGPoint(
                x: kPrimaries.reduce(CGFloat(0)) { $0 + $1.position.x } / CGFloat(max(1, kPrimaries.count)),
                y: kPrimaries.reduce(CGFloat(0)) { $0 + $1.position.y } / CGFloat(max(1, kPrimaries.count))
            )
            let kBaryDrift = hypot(kBary.x - denseBounds.midX, kBary.y - denseBounds.midY)
            check(kPrimaries.count == kCore && kPrimaries.allSatisfy { $0.coreCount == kCore }
                  && kMinGap > 8.0 && kBaryDrift < 12.0,
                  "K=\(kCore) multi-star system with 8 satellites stays collision-free over 30 s (minGap=\(String(format: "%.1f", kMinGap))pt, baryDrift=\(String(format: "%.1f", kBaryDrift))pt)")
        }

        // 6j. Drag-and-flick perturbation in 12-body binary system re-stabilizes cleanly with zero collisions in t=11..15 s
        // (allows any body disrupted by the high-speed core flick to finish its 6.2 s stream + 2.0 s accretion + settle cycle).
        var perturbWorld = StarPhysicsWorld(
            bodies: denseSpecs.map { s in
                StarBody(id: s.id, position: CGPoint(x: denseBounds.midX, y: denseBounds.midY), mass: s.mass, rawMass: s.mass, radius: s.radius, celestialType: s.type)
            }
        )
        perturbWorld.arrangeInStableOrbits(bounds: denseBounds, gravityScale: 1.0, spacingScale: 1.1, enforceHierarchy: true)
        if let dragTarget = perturbWorld.bodies.first(where: { !$0.isPrimary })?.id {
            perturbWorld.beginDrag(id: dragTarget, at: CGPoint(x: denseBounds.midX + 200, y: denseBounds.midY), time: 0.0)
            perturbWorld.drag(id: dragTarget, to: CGPoint(x: denseBounds.midX + 40, y: denseBounds.midY + 60), time: 0.02)
            perturbWorld.drag(id: dragTarget, to: CGPoint(x: denseBounds.midX + 10, y: denseBounds.midY + 95), time: 0.04)
            perturbWorld.endDrag(id: dragTarget, time: 0.04)
        }
        var postSettleMinGap: CGFloat = .infinity
        var allIntactPostSettle = true
        for tick in 0..<1800 { // 15.0 s at 120 Hz
            perturbWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: denseSettings)
            if tick >= 1320 { // final 4 seconds (t = 11..15 s)
                if perturbWorld.bodies.contains(where: \.isDisrupted) {
                    allIntactPostSettle = false
                }
                for i in 0..<(perturbWorld.bodies.count - 1) {
                    for j in (i + 1)..<perturbWorld.bodies.count {
                        let a = perturbWorld.bodies[i]
                        let b = perturbWorld.bodies[j]
                        let gap = hypot(b.position.x - a.position.x, b.position.y - a.position.y) - (a.radius + b.radius)
                        postSettleMinGap = min(postSettleMinGap, gap)
                    }
                }
            }
        }
        check(postSettleMinGap > 10.0 && allIntactPostSettle,
              "12-body binary system re-stabilizes cleanly after drag-and-flick perturbation (t=11..15s minGap=\(String(format: "%.1f", postSettleMinGap))pt)")

        // 6k. Gravity Slingshot Mode settings round-trip & legacy default.
        var slingSettings = StarSettings.default
        slingSettings.slingshotModeEnabled = true
        let encodedSling = try! JSONEncoder().encode(slingSettings)
        let decodedSling = try! JSONDecoder().decode(StarSettings.self, from: encodedSling).clamped
        let legacyStarJSON = Data(#"{"gravityScale":1.0,"orbitSpacingScale":1.0}"#.utf8)
        let decodedLegacySling = try! JSONDecoder().decode(StarSettings.self, from: legacyStarJSON)
        check(decodedSling.slingshotModeEnabled == true && decodedLegacySling.slingshotModeEnabled == false,
              "StarSettings.slingshotModeEnabled round-trips cleanly and defaults to false on legacy JSON")

        // 6l. arrangeForSlingshot with 12 bodies creates 3 gravity anchors, 1 ready projectile, and 8 queued projectiles in a row behind launchPoint.
        var slingArena = StarPhysicsWorld(
            bodies: denseSpecs.map { s in
                StarBody(id: s.id, position: CGPoint(x: denseBounds.midX, y: denseBounds.midY), mass: s.mass, rawMass: s.mass, radius: s.radius, celestialType: s.type)
            }
        )
        slingArena.arrangeForSlingshot(bounds: denseBounds, gravityScale: 1.0, spacingScale: 1.0)
        let slingAnchors = slingArena.bodies.filter(\.isPrimary)
        let slingReady = slingArena.bodies.filter { $0.slingshotState == .ready }
        let slingQueued = slingArena.bodies.compactMap { b -> (slot: Int, body: StarBody)? in
            if case .queued(let idx) = b.slingshotState { return (idx, b) }
            return nil
        }.sorted { $0.slot < $1.slot }
        let lp = slingArena.resolvedSlingshotLaunchPoint(in: denseBounds)
        var slingMinInitGap: CGFloat = .infinity
        for i in 0..<(slingArena.bodies.count - 1) {
            for j in (i + 1)..<slingArena.bodies.count {
                let a = slingArena.bodies[i]
                let b = slingArena.bodies[j]
                let effRA: CGFloat
                if case .queued = a.slingshotState { effRA = a.radius * StarPhysicsTuning.slingshotQueueScale } else { effRA = a.radius }
                let effRB: CGFloat
                if case .queued = b.slingshotState { effRB = b.radius * StarPhysicsTuning.slingshotQueueScale } else { effRB = b.radius }
                let g = hypot(b.position.x - a.position.x, b.position.y - a.position.y) - (effRA + effRB)
                slingMinInitGap = min(slingMinInitGap, g)
            }
        }
        let anchorXs = slingAnchors.map(\.position.x)
        let anchorSpread = (anchorXs.max() ?? 0) - (anchorXs.min() ?? 0)
        let readyToFirstDist: CGFloat
        let expectedReadyQueueDist: CGFloat
        if let rBody = slingReady.first, let q0 = slingQueued.first?.body {
            readyToFirstDist = hypot(q0.position.x - rBody.position.x, q0.position.y - rBody.position.y)
            expectedReadyQueueDist = rBody.radius + q0.radius * StarPhysicsTuning.slingshotQueueScale + 75.0
        } else {
            readyToFirstDist = 0
            expectedReadyQueueDist = 999
        }
        check(slingAnchors.count == 3 && slingReady.count == 1 && slingQueued.count == 8
              && slingQueued.map(\.slot) == Array(0..<8)
              && anchorSpread > denseBounds.width * 0.25
              && slingMinInitGap > 8.0
              && hypot(slingReady[0].position.x - lp.x, slingReady[0].position.y - lp.y) < 1.0
              && readyToFirstDist >= expectedReadyQueueDist
              && slingReady.allSatisfy { $0.speed == 0 && $0.mass < 1.0 }
              && slingQueued.allSatisfy { $0.body.speed == 0 && $0.body.mass < 1.0 }
              && slingAnchors.allSatisfy { $0.homePosition != nil && $0.mass >= 260.0 },
              "arrangeForSlingshot builds 3 gravity anchors, 1 ready body at launch point, and 8 queued bodies with clear separation (spread=\(Int(anchorSpread))pt, minGap=\(Int(slingMinInitGap))pt, readyToQ0=\(Int(readyToFirstDist))pt)")

        // 6m. Off-screen fly-out & timed return (1.5...6.5 s).
        var returnWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "well", position: CGPoint(x: denseBounds.midX, y: denseBounds.midY), mass: 360, isPrimary: true, radius: 42, celestialType: .redGiant, homePosition: CGPoint(x: denseBounds.midX, y: denseBounds.midY)),
            StarBody(id: "probe", position: CGPoint(x: denseBounds.maxX - 80, y: denseBounds.midY), velocity: CGVector(dx: 1350, dy: 120), mass: 0.25, radius: 24, celestialType: .comet)
        ])
        var exitedAt: Double?
        var returnedAt: Double?
        var maxOutDist: CGFloat = 0
        for tick in 1..<(10 * 120) {
            returnWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: slingSettings)
            let p = returnWorld.bodies[1].position
            let t = Double(tick) / 120.0
            let dxOut = p.x < denseBounds.minX ? denseBounds.minX - p.x : (p.x > denseBounds.maxX ? p.x - denseBounds.maxX : 0)
            let dyOut = p.y < denseBounds.minY ? denseBounds.minY - p.y : (p.y > denseBounds.maxY ? p.y - denseBounds.maxY : 0)
            let outD = hypot(dxOut, dyOut)
            maxOutDist = max(maxOutDist, outD)
            if exitedAt == nil && outD > 1.0 {
                exitedAt = t
            } else if exitedAt != nil && returnedAt == nil && outD <= 0.0 {
                returnedAt = t
                break
            }
        }
        let returnDuration = (returnedAt ?? 99.0) - (exitedAt ?? 0.0)
        check(exitedAt != nil && returnedAt != nil && maxOutDist > 200.0
              && returnDuration >= 1.5 && returnDuration <= 6.5
              && returnWorld.bodies[1].velocity.dx.isFinite && returnWorld.bodies[1].velocity.dy.isFinite,
              "slingshot projectile flies off-screen and curves back cleanly in \(String(format: "%.2f", returnDuration)) s (maxOut=\(Int(maxOutDist))pt)")

        // 6n. Gravity-assist deflection & trajectory preview match simulation.
        var assistWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "aWell", position: CGPoint(x: 720, y: 430), mass: 420, isPrimary: true, radius: 44, celestialType: .blackHole, homePosition: CGPoint(x: 720, y: 430)),
            StarBody(id: "aProbe", position: CGPoint(x: 420, y: 310), velocity: CGVector(dx: 380, dy: 0), mass: 0.25, radius: 22, celestialType: .comet)
        ])
        let previewPts = assistWorld.predictTrajectory(
            for: "aProbe",
            steps: 36,
            dt: 1.0 / 30.0,
            bounds: denseBounds,
            gravityScale: 1.0,
            slingshotMode: true
        )
        let initDir = atan2(assistWorld.bodies[1].velocity.dy, assistWorld.bodies[1].velocity.dx)
        for _ in 0..<36 {
            assistWorld.step(dt: 1.0 / 30.0, bounds: denseBounds, settings: slingSettings)
        }
        let endDir = atan2(assistWorld.bodies[1].velocity.dy, assistWorld.bodies[1].velocity.dx)
        let deflection = abs(endDir - initDir)
        let previewErr = previewPts.last.map { hypot($0.x - assistWorld.bodies[1].position.x, $0.y - assistWorld.bodies[1].position.y) } ?? 999
        check(deflection > 0.15 && previewErr < 2.0,
              "slingshot gravity well bends trajectory and predictTrajectory matches simulation (deflection=\(String(format: "%.2f", deflection)) rad, err=\(String(format: "%.2f", previewErr))pt)")

        // 6o. Dragging a gravity anchor updates its homePosition and keeps it anchored over 2 s.
        var anchorWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "dragWell", position: CGPoint(x: 500, y: 430), mass: 360, isPrimary: true, radius: 40, celestialType: .redGiant, homePosition: CGPoint(x: 500, y: 430)),
            StarBody(id: "nearSat", position: CGPoint(x: 680, y: 430), velocity: CGVector(dx: 0, dy: 240), mass: 0.25, radius: 22, celestialType: .comet)
        ])
        let newHome = CGPoint(x: 920, y: 520)
        anchorWorld.beginDrag(id: "dragWell", at: CGPoint(x: 500, y: 430), time: 0.0)
        anchorWorld.drag(id: "dragWell", to: newHome, time: 0.1)
        anchorWorld.endDrag(id: "dragWell", time: 0.1, slingshotMode: true)
        for _ in 0..<240 {
            anchorWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: slingSettings)
        }
        let anchorDrift = hypot(anchorWorld.bodies[0].position.x - newHome.x, anchorWorld.bodies[0].position.y - newHome.y)
        check(anchorWorld.bodies[0].homePosition == newHome && anchorDrift < 5.0,
              "dragging a slingshot gravity anchor updates its homePosition and holds steady (drift=\(String(format: "%.2f", anchorDrift))pt)")

        // 6p. Arcade launch transitions ready -> free, promotes queued(0) -> advancing, and glides smoothly into launchPoint.
        var queueWorld = slingArena
        let readyID = queueWorld.bodies.first { $0.slingshotState == .ready }!.id
        let q0ID = queueWorld.bodies.first { $0.slingshotState == .queued(0) }!.id
        let q1ID = queueWorld.bodies.first { $0.slingshotState == .queued(1) }!.id
        let launchOrigin = queueWorld.resolvedSlingshotLaunchPoint(in: denseBounds)
        let q0StartPos = queueWorld.body(id: q0ID)!.position
        let q0StartDist = hypot(q0StartPos.x - launchOrigin.x, q0StartPos.y - launchOrigin.y)
        queueWorld.beginDrag(id: readyID, at: launchOrigin, time: 0.0)
        queueWorld.drag(id: readyID, to: CGPoint(x: launchOrigin.x - 110, y: launchOrigin.y - 40), time: 0.1)
        queueWorld.endDrag(id: readyID, time: 0.1, slingshotMode: true)
        let launchedBody = queueWorld.body(id: readyID)!
        let q0AfterRelease = queueWorld.body(id: q0ID)!
        let q1AfterRelease = queueWorld.body(id: q1ID)!
        check(launchedBody.slingshotState == .free && launchedBody.speed > 200.0
              && q0AfterRelease.slingshotState == .advancing
              && q1AfterRelease.slingshotState == .queued(0),
              "launching ready projectile frees it and promotes queued(0) -> advancing while shifting remaining queue")
        for _ in 0..<30 { // 0.25 s at 120 Hz
            queueWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: slingSettings)
        }
        let q0Mid = queueWorld.body(id: q0ID)!
        let q0MidDist = hypot(q0Mid.position.x - launchOrigin.x, q0Mid.position.y - launchOrigin.y)
        let smoothlyMidway = (q0Mid.slingshotState == .advancing) && q0MidDist > 15.0 && q0MidDist < (q0StartDist - 10.0)
        for _ in 0..<150 { // total 1.5 s
            queueWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: slingSettings)
        }
        let q0Final = queueWorld.body(id: q0ID)!
        let q0FinalDist = hypot(q0Final.position.x - launchOrigin.x, q0Final.position.y - launchOrigin.y)
        check(smoothlyMidway && q0Final.slingshotState == .ready && q0FinalDist < 2.0,
              "advancing projectile glides gradually (0.25s dist=\(Int(q0MidDist))/\(Int(q0StartDist))pt) and seats ready at launchPoint within 1.5s (finalDist=\(String(format: "%.2f", q0FinalDist))pt)")

        // 6q. Moving the launch point snaps ready body, flips queue direction near left edge, and ignores free-flying bodies.
        let freePosBeforeMove = queueWorld.body(id: readyID)!.position
        let edgeLP = CGPoint(x: denseBounds.minX + 70, y: denseBounds.minY + 180)
        queueWorld.setSlingshotLaunchPoint(edgeLP, bounds: denseBounds, snapReadyBody: true)
        let movedDirX = queueWorld.slingshotQueueDirectionX(launchPoint: edgeLP, bounds: denseBounds)
        let readyAfterMove = queueWorld.body(id: q0ID)!
        let freePosAfterMove = queueWorld.body(id: readyID)!.position
        let edgeSlots = queueWorld.slingshotQueueSlotPositions(bounds: denseBounds)
        let allSlotsInBounds = edgeSlots.orderedSlotCenters.allSatisfy { pt in
            denseBounds.insetBy(dx: 8, dy: 8).contains(pt)
        }
        check(movedDirX > 0
              && hypot(readyAfterMove.position.x - edgeLP.x, readyAfterMove.position.y - edgeLP.y) < 1.0
              && freePosAfterMove == freePosBeforeMove
              && allSlotsInBounds,
              "moving launch point near left edge flips queue right, snaps ready body, keeps slots in bounds, and leaves flying body unaffected")

        // 6r. Small click/cancelled pull on ready body does NOT launch and glides back to launchPoint.
        var cancelWorld = slingArena
        let cancelID = cancelWorld.bodies.first { $0.slingshotState == .ready }!.id
        let cancelOrigin = cancelWorld.resolvedSlingshotLaunchPoint(in: denseBounds)
        cancelWorld.beginDrag(id: cancelID, at: cancelOrigin, time: 0.0)
        cancelWorld.drag(id: cancelID, to: CGPoint(x: cancelOrigin.x + 4, y: cancelOrigin.y + 2), time: 0.05)
        cancelWorld.endDrag(id: cancelID, time: 0.05, slingshotMode: true)
        for _ in 0..<60 {
            cancelWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: slingSettings)
        }
        let cancelBody = cancelWorld.body(id: cancelID)!
        let cancelDist = hypot(cancelBody.position.x - cancelOrigin.x, cancelBody.position.y - cancelOrigin.y)
        check(cancelBody.slingshotState == .ready && cancelBody.speed == 0 && cancelDist < 1.0
              && cancelWorld.bodies.filter { $0.slingshotState == .advancing }.isEmpty,
              "tiny pull or click on ready body stays ready without advancing queue (dist=\(String(format: "%.2f", cancelDist))pt)")

        // 6s. Launched projectile accumulates km flight distance and automatically returns to the waiting queue instead of orbiting forever.
        var autoReturnWorld = slingArena
        let retID = autoReturnWorld.bodies.first { $0.slingshotState == .ready }!.id
        let retOrigin = autoReturnWorld.resolvedSlingshotLaunchPoint(in: denseBounds)
        autoReturnWorld.beginDrag(id: retID, at: retOrigin, time: 0.0)
        autoReturnWorld.drag(id: retID, to: CGPoint(x: retOrigin.x - 160, y: retOrigin.y - 60), time: 0.1)
        autoReturnWorld.endDrag(id: retID, time: 0.1, slingshotMode: true)
        var peakFlightDistPt: CGFloat = 0
        var sawReturning = false
        var redocked = false
        for _ in 0..<(16 * 120) {
            autoReturnWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: slingSettings)
            guard let b = autoReturnWorld.body(id: retID) else { break }
            peakFlightDistPt = max(peakFlightDistPt, b.flightDistancePt)
            if b.slingshotState == .returning {
                sawReturning = true
            } else if sawReturning {
                if case .queued = b.slingshotState {
                    redocked = true
                    break
                } else if b.slingshotState == .ready {
                    redocked = true
                    break
                }
            }
        }
        let formattedDist = StarPhysicsTuning.formatDistanceKm(peakFlightDistPt)
        check(peakFlightDistPt > 200.0 && formattedDist.hasSuffix(" km") && sawReturning && redocked,
              "launched projectile tracks km distance (\(formattedDist)), auto-returns, and redocks into queue without staying trapped in orbit")

        // 6t. recommendedSlingshotTrajectory returns a collision-free gravity-boosted fastest path.
        let recOpt = slingArena.recommendedSlingshotTrajectory(bounds: denseBounds, gravityScale: 1.0)
        var recCollisionFree = false
        var recSpeedGain: CGFloat = 0
        if let rec = recOpt {
            let launchSpd = hypot(rec.launchVelocity.dx, rec.launchVelocity.dy)
            recSpeedGain = rec.peakSpeedPtPerSec - launchSpd
            let wellBodies = slingArena.bodies.filter(\.isPrimary)
            let rReady = slingArena.bodies.first { $0.slingshotState == .ready }?.radius ?? 28.0
            recCollisionFree = rec.path.allSatisfy { pt in
                wellBodies.allSatisfy { w in
                    hypot(pt.x - w.position.x, pt.y - w.position.y) >= (w.radius + rReady + 2.0)
                }
            }
        }
        check(recOpt != nil
              && (recOpt?.path.count ?? 0) >= 20
              && (recOpt.map { denseBounds.contains($0.suggestedPullPoint) } ?? false)
              && recCollisionFree
              && recSpeedGain > 0,
              "recommendedSlingshotTrajectory finds a collision-free gravity-boosted path (points=\(recOpt?.path.count ?? 0), speedGain=+\(Int(recSpeedGain))pt/s)")

        // 7. Momentum conservation in elastic body-body collision (gravity disabled).
        var collisionWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "cA", position: CGPoint(x: 400, y: 400), velocity: CGVector(dx: 220, dy: 0), mass: 20, radius: 40, celestialType: .whiteDwarf),
            StarBody(id: "cB", position: CGPoint(x: 478, y: 400), velocity: CGVector(dx: -80, dy: 0), mass: 10, radius: 40, celestialType: .redDwarf)
        ])
        let pBefore = collisionWorld.totalLinearMomentum
        var zeroGSettings = StarSettings.default
        zeroGSettings.gravityScale = 0.0
        zeroGSettings.tidalCircularization = 0.0
        collisionWorld.step(dt: 1.0 / 120.0, bounds: starBounds, settings: zeroGSettings)
        let pAfter = collisionWorld.totalLinearMomentum
        check(abs(pAfter.dx - pBefore.dx) < 1e-2 && abs(pAfter.dy - pBefore.dy) < 1e-2
              && collisionWorld.bodies[1].velocity.dx > collisionWorld.bodies[0].velocity.dx,
              "elastic celestial collision conserves linear momentum and separates bodies")

        // 7b. Excitation -> Auto-Settle: strong flick triggers free flight then smoothly settles back to zero.
        let exciteBounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
        var exciteWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "sun", position: CGPoint(x: 600, y: 400), mass: 300, rawMass: 300, radius: 36, celestialType: .mainSequenceStar),
            StarBody(id: "planet", position: CGPoint(x: 780, y: 400), mass: 4, rawMass: 4, radius: 22, celestialType: .rockyPlanet)
        ])
        exciteWorld.arrangeInStableOrbits(bounds: exciteBounds, gravityScale: 1.0, spacingScale: 1.0, enforceHierarchy: true)
        let startPlanetPos = exciteWorld.body(id: "planet")!.position
        let startPlanetR = hypot(startPlanetPos.x - 600, startPlanetPos.y - 400)
        exciteWorld.beginDrag(id: "planet", at: startPlanetPos, time: 0.0)
        exciteWorld.drag(id: "planet", to: CGPoint(x: startPlanetPos.x + 28, y: startPlanetPos.y + 8), time: 0.02)
        exciteWorld.drag(id: "planet", to: CGPoint(x: startPlanetPos.x + 56, y: startPlanetPos.y + 18), time: 0.04)
        exciteWorld.endDrag(id: "planet", time: 0.04)
        let excitementAfterFlick = exciteWorld.body(id: "planet")!.excitement
        var exciteSettings = StarSettings.default
        exciteSettings.tidalCircularization = 1.0
        var maxRadialDrift: CGFloat = 0
        for _ in 0..<180 { // first 1.5 s at 120 Hz (free flight window)
            exciteWorld.step(dt: 1.0 / 120.0, bounds: exciteBounds, settings: exciteSettings)
            if let p = exciteWorld.body(id: "planet"), let s = exciteWorld.body(id: "sun") {
                let r = hypot(p.position.x - s.position.x, p.position.y - s.position.y)
                maxRadialDrift = max(maxRadialDrift, abs(r - startPlanetR))
            }
        }
        for _ in 0..<600 { // additional 5.0 s (total 6.5 s idle)
            exciteWorld.step(dt: 1.0 / 120.0, bounds: exciteBounds, settings: exciteSettings)
        }
        let settledPlanet = exciteWorld.body(id: "planet")!
        let settledSun = exciteWorld.body(id: "sun")!
        let sdx = settledPlanet.position.x - settledSun.position.x
        let sdy = settledPlanet.position.y - settledSun.position.y
        let sDist = max(hypot(sdx, sdy), 1.0)
        let settledVr = abs(((settledPlanet.velocity.dx - settledSun.velocity.dx) * sdx + (settledPlanet.velocity.dy - settledSun.velocity.dy) * sdy) / sDist)
        check(excitementAfterFlick >= 0.99 && maxRadialDrift > 25.0
              && settledPlanet.excitement == 0.0 && settledVr < 15.0,
              "flicked satellite flies freely then auto-settles (excite=\(String(format: "%.2f", excitementAfterFlick)), maxDrift=\(Int(maxRadialDrift))pt, finalVr=\(String(format: "%.1f", settledVr))pt/s)")

        // 7c. Collision wake-up & lively bounce under tidal=1.0, then auto-settle.
        var wakeColWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "wcA", position: CGPoint(x: 400, y: 400), velocity: CGVector(dx: 220, dy: 0), mass: 10, radius: 30, celestialType: .rockyPlanet),
            StarBody(id: "wcB", position: CGPoint(x: 458, y: 400), velocity: .zero, mass: 10, radius: 30, celestialType: .rockyPlanet)
        ])
        var wakeColSettings = StarSettings.default
        wakeColSettings.gravityScale = 0.0
        wakeColSettings.tidalCircularization = 1.0
        wakeColWorld.step(dt: 1.0 / 120.0, bounds: starBounds, settings: wakeColSettings)
        let struckBody = wakeColWorld.body(id: "wcB")!
        let struckSpeedAfterImpact = struckBody.speed
        for _ in 0..<720 { // 6.0 s idle
            wakeColWorld.step(dt: 1.0 / 120.0, bounds: starBounds, settings: wakeColSettings)
        }
        // With idle restitution 0.25, equal-mass head-on gives 0.625 * 220 = 137.5 pt/s; excited bounce should exceed 165 pt/s.
        check(struckBody.excitement > 0.3 && struckSpeedAfterImpact > 165.0
              && wakeColWorld.body(id: "wcB")!.excitement == 0.0,
              "collision wakes struck satellite with lively restitution then settles (excite=\(String(format: "%.2f", struckBody.excitement)), vB=\(String(format: "%.1f", struckSpeedAfterImpact))pt/s)")

        // 7d. Shaking a primary star wakes satellites in its own system without disturbing isolated systems.
        var shakeWorld = StarPhysicsWorld(
            bodies: [
                StarBody(id: "s1_core", systemID: "sys1", position: CGPoint(x: 300, y: 400), mass: 300, rawMass: 300, targetOrbitRadius: 0, isPrimary: true, radius: 36, celestialType: .mainSequenceStar),
                StarBody(id: "s1_sat", systemID: "sys1", position: CGPoint(x: 450, y: 400), mass: 2, rawMass: 2, targetOrbitRadius: 150, isPrimary: false, radius: 22, celestialType: .rockyPlanet),
                StarBody(id: "s2_core", systemID: "sys2", position: CGPoint(x: 900, y: 400), mass: 300, rawMass: 300, targetOrbitRadius: 0, isPrimary: true, radius: 36, celestialType: .mainSequenceStar),
                StarBody(id: "s2_sat", systemID: "sys2", position: CGPoint(x: 1050, y: 400), mass: 2, rawMass: 2, targetOrbitRadius: 150, isPrimary: false, radius: 22, celestialType: .rockyPlanet)
            ],
            systems: [
                StarSystemRegion(id: "sys1", title: "One", center: CGPoint(x: 300, y: 400), radiusX: 240, radiusY: 240, accentHex: "#FFD166"),
                StarSystemRegion(id: "sys2", title: "Two", center: CGPoint(x: 900, y: 400), radiusX: 240, radiusY: 240, accentHex: "#4DA6FF")
            ]
        )
        shakeWorld.beginDrag(id: "s1_core", at: CGPoint(x: 300, y: 400), time: 0.0)
        shakeWorld.drag(id: "s1_core", to: CGPoint(x: 330, y: 410), time: 0.02)
        shakeWorld.drag(id: "s1_core", to: CGPoint(x: 365, y: 420), time: 0.04)
        let ownSatExcite = shakeWorld.body(id: "s1_sat")!.excitement
        let otherSatExcite = shakeWorld.body(id: "s2_sat")!.excitement
        let otherCoreExcite = shakeWorld.body(id: "s2_core")!.excitement
        check(ownSatExcite > 0.3 && otherSatExcite == 0.0 && otherCoreExcite == 0.0,
              "shaking a primary star wakes only its own system (own=\(String(format: "%.2f", ownSatExcite)), other=\(String(format: "%.2f", otherSatExcite)))")

        // 7e. Roche limit disruption spawns lightweight explosion particles only (no heavy VFX), then re-accretes cleanly.
        let rocheBounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
        var rocheWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "bh", position: CGPoint(x: 600, y: 400), mass: 400, rawMass: 400, isPrimary: true, radius: 42, celestialType: .blackHole),
            StarBody(id: "comet", position: CGPoint(x: 705, y: 400), velocity: CGVector(dx: -120, dy: 80), mass: 1, rawMass: 1, targetOrbitRadius: 210, isPrimary: false, radius: 22, celestialType: .comet, excitement: 1.0)
        ])
        var rocheSettings = StarSettings.default
        rocheSettings.tidalCircularization = 1.0
        var didDisrupt = false
        var peakDebrisCount = 0
        var anyHeavyVFX = false
        for _ in 0..<180 { // first 1.5 s
            rocheWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: rocheSettings)
            if let c = rocheWorld.body(id: "comet"), c.isDisrupted {
                didDisrupt = true
            }
            peakDebrisCount = max(peakDebrisCount, rocheWorld.debris.filter { $0.parentID == "comet" }.count)
            if !rocheWorld.shockwaves.isEmpty
                || !rocheWorld.plasmaBridges.isEmpty
                || !rocheWorld.plasmaClouds.isEmpty
                || !rocheWorld.jets.isEmpty {
                anyHeavyVFX = true
            }
        }
        // Step another 3.0 s (total 4.5 s > 2.4 s stream + 1.1 s accretion).
        for _ in 0..<360 {
            rocheWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: rocheSettings)
        }
        let reformedComet = rocheWorld.body(id: "comet")!
        let remainingShards = rocheWorld.debris.filter { $0.parentID == "comet" }.count
        check(didDisrupt && peakDebrisCount >= 18 && !anyHeavyVFX
              && rocheWorld.shockwaves.isEmpty && rocheWorld.plasmaBridges.isEmpty
              && rocheWorld.plasmaClouds.isEmpty && rocheWorld.jets.isEmpty
              && !reformedComet.isDisrupted && remainingShards == 0,
              "Roche limit disruption spawns explosion particles only (no shockwave/bridge/cloud/jet) and re-accretes cleanly (shards=\(peakDebrisCount))")

        // 7f. High-energy impact shatter & explosion particles under tidal=1.0, then re-accretion.
        var shatterWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "shSun", position: CGPoint(x: 600, y: 120), mass: 300, rawMass: 300, isPrimary: true, radius: 34, celestialType: .mainSequenceStar),
            StarBody(id: "shA", position: CGPoint(x: 500, y: 450), velocity: CGVector(dx: 420, dy: 0), mass: 10, rawMass: 10, targetOrbitRadius: 340, radius: 24, celestialType: .gasGiant, excitement: 1.0),
            StarBody(id: "shB", position: CGPoint(x: 546, y: 450), velocity: CGVector(dx: -80, dy: 0), mass: 2, rawMass: 2, targetOrbitRadius: 340, radius: 22, celestialType: .rockyPlanet, excitement: 0.2)
        ])
        shatterWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: rocheSettings)
        let shBDisrupted = shatterWorld.body(id: "shB")!.isDisrupted
        let shHasSparks = shatterWorld.debris.contains { $0.parentID.isEmpty }
        let shHasShards = shatterWorld.debris.filter { $0.parentID == "shB" }.count >= 18
        let shNoHeavyVFX = shatterWorld.shockwaves.isEmpty && shatterWorld.plasmaClouds.isEmpty
        for _ in 0..<540 { // 4.5 s to finish 2.4 s stream + 1.1 s accretion
            shatterWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: rocheSettings)
        }
        check(shBDisrupted && shHasSparks && shHasShards && shNoHeavyVFX
              && !shatterWorld.body(id: "shB")!.isDisrupted,
              "high-energy collision shatters lighter satellite into explosion particles only and reforms cleanly")

        // 7g. Calm idle 12-body binary system never triggers tidal stretching, disruption, or debris.
        var calmCheckWorld = StarPhysicsWorld(
            bodies: denseSpecs.map { s in
                StarBody(id: s.id, position: CGPoint(x: denseBounds.midX, y: denseBounds.midY), mass: s.mass, rawMass: s.mass, radius: s.radius, celestialType: s.type)
            }
        )
        calmCheckWorld.arrangeInStableOrbits(bounds: denseBounds, gravityScale: 1.0, spacingScale: 1.1, enforceHierarchy: true)
        var maxIdleStress: CGFloat = 0
        var maxIdleDamage: CGFloat = 0
        var anyIdleDisrupted = false
        for _ in 0..<600 { // 5.0 s idle
            calmCheckWorld.step(dt: 1.0 / 120.0, bounds: denseBounds, settings: denseSettings)
            for b in calmCheckWorld.bodies {
                maxIdleStress = max(maxIdleStress, b.tidalStress)
                maxIdleDamage = max(maxIdleDamage, b.tidalDamage)
                if b.isDisrupted { anyIdleDisrupted = true }
            }
        }
        check(maxIdleStress == 0 && maxIdleDamage == 0 && !anyIdleDisrupted && calmCheckWorld.debris.isEmpty
              && calmCheckWorld.plasmaBridges.isEmpty && calmCheckWorld.jets.isEmpty && calmCheckWorld.plasmaClouds.isEmpty,
              "calm idle 12-body binary system stays completely intact with zero tidal stress/debris/phenomena")

        // 7h. Dynamic comet tail overlay is disabled so Star Mode renders explosion particles only.
        var cometWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "cSun", position: CGPoint(x: 600, y: 400), mass: 300, rawMass: 300, isPrimary: true, radius: 36, celestialType: .mainSequenceStar),
            StarBody(id: "cNear", position: CGPoint(x: 740, y: 400), velocity: CGVector(dx: 0, dy: 140), mass: 0.6, rawMass: 0.6, targetOrbitRadius: 140, radius: 20, celestialType: .comet)
        ])
        cometWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: rocheSettings)
        check(cometWorld.cometTails.isEmpty,
              "dynamic comet tail VFX stay empty in lightweight particle-only Star Mode")

        // 8. Procedural CelestialRenderer produces valid premultiplied RGBA8 sprites for all 13 body types.
        var allSpritesValid = true
        for bodyType in CelestialBodyType.allCases {
            let spec = CelestialRenderSpec(pixelSize: 96, type: bodyType, seed: 123, isHighlighted: false)
            let buf = CelestialRenderer.renderBuffer(for: spec)
            guard buf.count == 96 * 96 * 4 else { allSpritesValid = false; continue }
            var nonEmpty = false
            var idx = 0
            while idx < buf.count {
                let r = buf[idx], g = buf[idx + 1], b = buf[idx + 2], a = buf[idx + 3]
                if r > a || g > a || b > a { allSpritesValid = false }
                if a > 20 { nonEmpty = true }
                idx += 4
            }
            if !nonEmpty || CelestialRenderer.image(for: spec) == nil {
                allSpritesValid = false
            }
        }
        check(allSpritesValid,
              "CelestialRenderer synthesizes valid non-empty premultiplied RGBA8 CGImages for all 13 celestial types")

        // 8b. Procedural CelestialVFXRenderer produces valid premultiplied RGBA8 sprites for all 5 VFX types.
        var allVFXValid = true
        for kind in CelestialVFXRenderer.VFXKind.allCases {
            let rendered = CelestialVFXRenderer.renderBuffer(kind: kind, accentHex: "#7CE8FF")
            guard rendered.bytes.count == rendered.width * rendered.height * 4 else { allVFXValid = false; continue }
            var nonEmpty = false
            var idx = 0
            while idx < rendered.bytes.count {
                let r = rendered.bytes[idx], g = rendered.bytes[idx + 1], b = rendered.bytes[idx + 2], a = rendered.bytes[idx + 3]
                if r > a || g > a || b > a { allVFXValid = false }
                if a > 20 { nonEmpty = true }
                idx += 4
            }
            if !nonEmpty || CelestialVFXRenderer.image(kind: kind, accentHex: "#7CE8FF") == nil {
                allVFXValid = false
            }
        }
        check(allVFXValid,
              "CelestialVFXRenderer synthesizes valid non-empty premultiplied RGBA8 CGImages for all 5 VFX sprite kinds")

        // 8c. StarSettings.collisionExplosionsEnabled defaults to true, round-trips false, and gates/clears explosions cleanly.
        var noBoomSettings = StarSettings.default
        check(noBoomSettings.collisionExplosionsEnabled == true,
              "StarSettings.collisionExplosionsEnabled defaults to true")
        noBoomSettings.collisionExplosionsEnabled = false
        let encodedNoBoom = try! JSONEncoder().encode(noBoomSettings)
        let decodedNoBoom = try! JSONDecoder().decode(StarSettings.self, from: encodedNoBoom).clamped
        let decodedLegacyNoBoom = try! JSONDecoder().decode(StarSettings.self, from: legacyStarJSON)
        check(decodedNoBoom.collisionExplosionsEnabled == false && decodedLegacyNoBoom.collisionExplosionsEnabled == true,
              "StarSettings.collisionExplosionsEnabled round-trips false and defaults to true on legacy JSON")

        var noBoomImpactWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "nbSun", position: CGPoint(x: 600, y: 120), mass: 300, rawMass: 300, isPrimary: true, radius: 34, celestialType: .mainSequenceStar),
            StarBody(id: "nbA", position: CGPoint(x: 500, y: 450), velocity: CGVector(dx: 420, dy: 0), mass: 10, rawMass: 10, targetOrbitRadius: 340, radius: 24, celestialType: .gasGiant, excitement: 1.0),
            StarBody(id: "nbB", position: CGPoint(x: 546, y: 450), velocity: CGVector(dx: -80, dy: 0), mass: 2, rawMass: 2, targetOrbitRadius: 340, radius: 22, celestialType: .rockyPlanet, excitement: 0.2)
        ])
        noBoomImpactWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: noBoomSettings)
        check(!noBoomImpactWorld.body(id: "nbB")!.isDisrupted
              && noBoomImpactWorld.body(id: "nbB")!.velocity.dx > 0
              && noBoomImpactWorld.debris.isEmpty
              && noBoomImpactWorld.shockwaves.isEmpty
              && noBoomImpactWorld.plasmaClouds.isEmpty,
              "high-speed collision bounces elastically with zero explosions/debris when collisionExplosionsEnabled is false")

        var noBoomRocheWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "nbrBH", position: CGPoint(x: 600, y: 400), mass: 400, rawMass: 400, isPrimary: true, radius: 42, celestialType: .blackHole),
            StarBody(id: "nbrComet", position: CGPoint(x: 705, y: 400), velocity: CGVector(dx: -120, dy: 80), mass: 1, rawMass: 1, targetOrbitRadius: 210, isPrimary: false, radius: 22, celestialType: .comet, excitement: 1.0)
        ])
        for _ in 0..<180 {
            noBoomRocheWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: noBoomSettings)
        }
        check(!noBoomRocheWorld.body(id: "nbrComet")!.isDisrupted
              && noBoomRocheWorld.plasmaBridges.isEmpty
              && noBoomRocheWorld.jets.isEmpty
              && noBoomRocheWorld.debris.isEmpty
              && noBoomRocheWorld.shockwaves.isEmpty
              && noBoomRocheWorld.plasmaClouds.isEmpty,
              "close Roche pass produces zero tidal disruption, bridges, jets, or debris when collisionExplosionsEnabled is false")

        var toggleOffWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "toSun", position: CGPoint(x: 600, y: 120), mass: 300, rawMass: 300, isPrimary: true, radius: 34, celestialType: .mainSequenceStar),
            StarBody(id: "toA", position: CGPoint(x: 500, y: 450), velocity: CGVector(dx: 420, dy: 0), mass: 10, rawMass: 10, targetOrbitRadius: 340, radius: 24, celestialType: .gasGiant, excitement: 1.0),
            StarBody(id: "toB", position: CGPoint(x: 546, y: 450), velocity: CGVector(dx: -80, dy: 0), mass: 2, rawMass: 2, targetOrbitRadius: 340, radius: 22, celestialType: .rockyPlanet, excitement: 0.2)
        ])
        toggleOffWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: rocheSettings)
        let sparksAreDust = toggleOffWorld.debris.filter { $0.parentID.isEmpty }.allSatisfy(\.isDust)
        let hadMidDisruption = toggleOffWorld.body(id: "toB")!.isDisrupted && !toggleOffWorld.debris.isEmpty
        toggleOffWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: noBoomSettings)
        check(sparksAreDust
              && hadMidDisruption
              && !toggleOffWorld.body(id: "toB")!.isDisrupted
              && toggleOffWorld.debris.isEmpty
              && toggleOffWorld.shockwaves.isEmpty
              && toggleOffWorld.plasmaClouds.isEmpty
              && toggleOffWorld.plasmaBridges.isEmpty
              && toggleOffWorld.jets.isEmpty,
              "transient collision sparks are marked isDust and disabling collisionExplosionsEnabled clears active disruptions immediately")

        // 8d. Repeated high-speed impacts cap transient sparks at StarPhysicsTuning.maxTransientSparks.
        var capWorld = StarPhysicsWorld(bodies: [
            StarBody(id: "capSun", position: CGPoint(x: 600, y: 120), mass: 300, rawMass: 300, isPrimary: true, radius: 34, celestialType: .mainSequenceStar),
            StarBody(id: "capA", position: CGPoint(x: 500, y: 450), velocity: CGVector(dx: 260, dy: 0), mass: 10, rawMass: 10, targetOrbitRadius: 340, radius: 24, celestialType: .gasGiant, excitement: 0.8),
            StarBody(id: "capB", position: CGPoint(x: 546, y: 450), velocity: CGVector(dx: -260, dy: 0), mass: 10, rawMass: 10, targetOrbitRadius: 340, radius: 24, celestialType: .gasGiant, excitement: 0.8)
        ])
        for k in 0..<20 {
            if let idxA = capWorld.bodies.firstIndex(where: { $0.id == "capA" }),
               let idxB = capWorld.bodies.firstIndex(where: { $0.id == "capB" }) {
                var a = capWorld.bodies[idxA]
                var b = capWorld.bodies[idxB]
                a.position = CGPoint(x: 500, y: 450)
                a.velocity = CGVector(dx: 240 + CGFloat(k % 3) * 10, dy: 0)
                b.position = CGPoint(x: 546, y: 450)
                b.velocity = CGVector(dx: -240, dy: 0)
                capWorld.upsert(a)
                capWorld.upsert(b)
            }
            capWorld.step(dt: 1.0 / 120.0, bounds: rocheBounds, settings: rocheSettings)
        }
        let transientCount = capWorld.debris.filter { $0.parentID.isEmpty }.count
        check(transientCount > 0 && transientCount <= StarPhysicsTuning.maxTransientSparks
              && capWorld.shockwaves.isEmpty,
              "transient explosion particles (\(transientCount)/\(StarPhysicsTuning.maxTransientSparks)) respect cap and emit zero shockwaves")

        // MARK: PlannerStore + native UndoManager integration & MainMenuStabilizer

        let umStore = temporaryStore()
        let um = UndoManager()
        um.groupsByEvent = false
        umStore.attachUndoManager(um)

        let umEntry = Entry(title: "Menu test task", kind: .task, subject: "History")
        um.beginUndoGrouping()
        check(umStore.save(umEntry, replacing: nil), "saving entry with attached UndoManager succeeds")
        um.endUndoGrouping()
        check(um.canUndo && um.undoActionName == "New “Menu test task”",
              "UndoManager tracks planner save with matching action name")

        um.beginUndoGrouping()
        umStore.togglePin(umEntry.id)
        um.endUndoGrouping()
        check(um.undoActionName == "Pin “Menu test task”" && umStore.pinnedEntries.count == 1,
              "UndoManager tracks pin action name")

        um.beginUndoGrouping()
        check(umStore.delete(umEntry.id), "deleting entry with attached UndoManager succeeds")
        um.endUndoGrouping()
        check(umStore.pendingUndo?.title == umEntry.title && um.undoActionName == "Delete “Menu test task”",
              "UndoManager tracks delete action name and shows undo banner")

        um.undo()
        check(umStore.entries.count == 1
              && umStore.pendingUndo == nil
              && um.canRedo
              && umStore.canRedo
              && umStore.redoLabel == "Delete “Menu test task”",
              "UndoManager.undo() restores deleted entry, clears banner, and enables redo")

        um.redo()
        check(umStore.entries.isEmpty && um.canUndo && umStore.canUndo && !umStore.canRedo,
              "UndoManager.redo() reapplies deletion and re-enables undo")

        // Direct store.undo() stays synchronized with an attached UndoManager
        umStore.undo()
        check(umStore.entries.count == 1 && umStore.canRedo && um.canRedo,
              "direct store.undo() stays synchronized with attached UndoManager")

        // New mutation after undo clears redoStack
        um.beginUndoGrouping()
        umStore.toggle(umEntry.id)
        um.endUndoGrouping()
        check(!umStore.canRedo && umStore.redoLabel == nil,
              "new planner mutation after undo clears redoStack")

        // Attaching UndoManager after prior mutations replays existing undoStack as separate undo steps
        let preloadedUndoStore = temporaryStore()
        let pEntry = Entry(title: "Preloaded task", kind: .task, subject: "Physics")
        _ = preloadedUndoStore.save(pEntry, replacing: nil)
        preloadedUndoStore.togglePin(pEntry.id)
        let lateUM = UndoManager()
        preloadedUndoStore.attachUndoManager(lateUM)
        check(lateUM.canUndo && lateUM.undoActionName == "Pin “Preloaded task”",
              "late-attached UndoManager replays top undoStack step")
        lateUM.undo()
        check(preloadedUndoStore.pinnedEntries.isEmpty
              && preloadedUndoStore.entries.count == 1
              && lateUM.canUndo
              && lateUM.undoActionName == "New “Preloaded task”",
              "late-attached UndoManager separates replayed undoStack steps")
        lateUM.undo()
        check(preloadedUndoStore.entries.isEmpty,
              "late-attached UndoManager undoes earlier replayed step")

        // MainMenuStabilizer locates localized Edit menu by standard selectors
        let mockMainMenu = NSMenu(title: "Main")
        let appRoot = NSMenuItem(title: "Memo", action: nil, keyEquivalent: "")
        appRoot.submenu = NSMenu(title: "Memo")
        let localizedEditRoot = NSMenuItem(title: "编辑", action: nil, keyEquivalent: "")
        let localizedEditMenu = NSMenu(title: "编辑")
        localizedEditMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        localizedEditMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        localizedEditRoot.submenu = localizedEditMenu
        mockMainMenu.addItem(appRoot)
        mockMainMenu.addItem(localizedEditRoot)
        check(MainMenuStabilizer.findEditMenu(in: mockMainMenu) === localizedEditMenu,
              "MainMenuStabilizer.findEditMenu locates localized Edit menu via standard selectors")

        // MainMenuStabilizer.stabilize populates empty menu once, detaches delegate, and preserves items on repeat calls
        let emptyEditMenu = NSMenu(title: "Edit")
        emptyEditMenu.autoenablesItems = false
        let fakeDelegate = DummyEditMenuDelegate()
        emptyEditMenu.delegate = fakeDelegate
        MainMenuStabilizer.stabilize(editMenu: emptyEditMenu)
        check(fakeDelegate.populateCalls == 1
              && emptyEditMenu.delegate == nil
              && emptyEditMenu.autoenablesItems
              && emptyEditMenu.items.count == 3,
              "MainMenuStabilizer.stabilize populates empty Edit menu once, detaches delegate, and enables autoenablesItems")
        MainMenuStabilizer.stabilize(editMenu: emptyEditMenu)
        check(fakeDelegate.populateCalls == 1
              && emptyEditMenu.delegate == nil
              && emptyEditMenu.items.count == 3,
              "MainMenuStabilizer.stabilize preserves existing Edit items on repeated calls")

        print("\n\(passed)/\(passed + failed) checks passed")
        if failed > 0 { exit(1) }
    }
}

private final class DummyEditMenuDelegate: NSObject, NSMenuDelegate {
    var populateCalls = 0

    func menuNeedsUpdate(_ menu: NSMenu) {
        populateCalls += 1
        menu.removeAllItems()
        menu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    }
}
