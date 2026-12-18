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

        let nearTarget = bubble("nearTask", x: 320, y: 580, radius: 44)
        let farTarget = bubble("farTask", x: 860, y: 620, radius: 44)

        // Quick tap (< 0.22s) cancels cleanly without launching.
        stick.beginHold(at: restPos, time: 1.0, bounds: screen, bodies: [nearTarget, farTarget])
        _ = stick.step(dt: 1.0 / 60.0, now: 1.08, bounds: screen, bodies: [nearTarget, farTarget])
        let launchedQuickTap = stick.endHold(time: 1.09, bounds: screen, bodies: [nearTarget, farTarget])
        check(!launchedQuickTap && stick.phase == .idle,
              "quick tap on wooden stick cancels cleanly without launching")

        // In-place long press (>= 0.22s) arms, locks onto nearest bubble, launches on release, and pierces it.
        stick.beginHold(at: restPos, time: 2.0, bounds: screen, bodies: [nearTarget, farTarget])
        let armedEvent = stick.step(dt: 1.0 / 60.0, now: 2.26, bounds: screen, bodies: [nearTarget, farTarget])
        check(armedEvent == .armed && stick.isArmed && stick.lockedTargetID == "nearTask",
              "holding the wooden stick arms it and locks onto the nearest bubble")
        let launchedLongPress = stick.endHold(time: 2.30, bounds: screen, bodies: [nearTarget, farTarget])
        check(launchedLongPress && stick.phase == .flying,
              "releasing an armed wooden stick launches it into flight")

        var piercedEntryID: String?
        var simNow = 2.30
        for _ in 0..<180 {
            simNow += 1.0 / 120.0
            let ev = stick.step(dt: 1.0 / 120.0, now: simNow, bounds: screen, bodies: [nearTarget, farTarget])
            if case .pierced(let id, _, _) = ev {
                piercedEntryID = id
            }
            if stick.phase == .idle { break }
        }
        check(piercedEntryID == "nearTask",
              "flying wooden stick pierces the target bubble cleanly without tunneling")
        check(stick.phase == .idle,
              "after piercing, the wooden stick glides and returns to rest in the top-left corner")

        // Manual drag-aim targets a specific distant bubble instead of the nearest bubble.
        stick.beginHold(at: restPos, time: 5.0, bounds: screen, bodies: [nearTarget, farTarget])
        stick.updateHold(cursor: farTarget.position, time: 5.15, bounds: screen, bodies: [nearTarget, farTarget])
        _ = stick.step(dt: 1.0 / 60.0, now: 5.16, bounds: screen, bodies: [nearTarget, farTarget])
        check(stick.hasManualAim && stick.isArmed && stick.lockedTargetID == "farTask",
              "holding and dragging toward a specific bubble locks onto that bubble")
        _ = stick.endHold(time: 5.18, bounds: screen, bodies: [nearTarget, farTarget])
        var manualPiercedID: String?
        simNow = 5.18
        for _ in 0..<240 {
            simNow += 1.0 / 120.0
            if case .pierced(let id, _, _) = stick.step(dt: 1.0 / 120.0, now: simNow, bounds: screen, bodies: [nearTarget, farTarget]) {
                manualPiercedID = id
            }
            if stick.phase == .idle { break }
        }
        check(manualPiercedID == "farTask",
              "manually aimed stick pierces the selected target bubble")

        // Missing all bubbles flies out of bounds and returns smoothly to .idle.
        stick.beginHold(at: restPos, time: 8.0, bounds: screen, bodies: [])
        _ = stick.step(dt: 1.0 / 60.0, now: 8.30, bounds: screen, bodies: [])
        _ = stick.endHold(time: 8.30, bounds: screen, bodies: [])
        simNow = 8.30
        for _ in 0..<240 {
            simNow += 1.0 / 120.0
            _ = stick.step(dt: 1.0 / 120.0, now: simNow, bounds: screen, bodies: [])
            if stick.phase == .idle { break }
        }
        check(stick.phase == .idle,
              "a launched wooden stick that misses all bubbles returns cleanly to rest")

        // Completing a pierced pinned task via PlannerStore.toggle marks it done and removes it from pinnedEntries.
        let pierceStore = temporaryStore()
        let pierceEntry = Entry(title: "Pierced Task", kind: .task, pinnedToDesktop: true)
        check(pierceStore.save(pierceEntry, replacing: nil), "saving a pinned entry for pierce completion succeeds")
        check(pierceStore.pinnedEntries.count == 1, "pinned entry starts visible as a desktop bubble")
        pierceStore.toggle(pierceEntry.id)
        check(pierceStore.entries.first(where: { $0.id == pierceEntry.id })?.done == true
              && pierceStore.pinnedEntries.isEmpty,
              "piercing a pinned bubble marks the task done and removes its desktop bubble")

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

        print("\n\(passed)/\(passed + failed) checks passed")
        if failed > 0 { exit(1) }
    }
}
