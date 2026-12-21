import AppKit
import SwiftUI

// MARK: - Desktop Bubbles & Stickies Settings Sheet

private enum StickySettingsTab: String, CaseIterable, Identifiable {
    case appearance
    case typography
    case layout

    var id: Self { self }

    var title: String {
        switch self {
        case .appearance: "Appearance"
        case .typography: "Text & Paper"
        case .layout: "Layout & Details"
        }
    }
}

struct BubbleSettingsView: View {
    @ObservedObject var settingsStore: BubbleSettingsStore
    let tiltProvider: BubbleTiltProvider
    @ObservedObject var store: PlannerStore
    @ObservedObject var stickyStateStore: StickyStateStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stickyTab: StickySettingsTab = .appearance

    private var settings: BubbleSettings { settingsStore.settings }
    private var isStickiesMode: Bool { settings.displayMode == .stickies }
    private var isStarsMode: Bool { settings.displayMode == .stars }

    private var samplePreviewEntry: Entry {
        if let firstPinned = store.pinnedEntries.first {
            return firstPinned
        }
        let tomorrow = DateText.calendar.date(byAdding: .day, value: 2, to: .now) ?? .now
        return Entry(
            title: "Physics Lab",
            kind: .task,
            subject: "Physics",
            date: DateText.day(tomorrow),
            priority: .high,
            pinnedToDesktop: true
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    masterAndLayerCard
                    if isStarsMode {
                        starSystemsCard
                        starPhysicsAndOrbitsCard
                        starMassHierarchyCard
                    } else if isStickiesMode {
                        Picker("Stickies Settings Category", selection: $stickyTab) {
                            ForEach(StickySettingsTab.allCases) { tab in
                                Text(tab.title).tag(tab)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        switch stickyTab {
                        case .appearance:
                            stickyPresetsCard
                            stickyColorAndOpacityCard
                            stickySurfaceAndDepthCard
                        case .typography:
                            stickyFontAndSizeCard
                            stickyInkAndLinesCard
                        case .layout:
                            stickyShapeAndLayoutCard
                            stickyContentFieldsCard
                        }

                        stickyPerNoteTipAndReset
                    } else {
                        appearanceCard
                        bubbleContentCard
                        behaviorCard
                        BubbleTiltControlCard(settingsStore: settingsStore, tiltProvider: tiltProvider)
                    }
                    if let errorText = settingsStore.message {
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if let stickyErr = stickyStateStore.message {
                        Text(stickyErr)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
            }
            .frame(height: 540)
            Divider()
            footerBar
        }
        .frame(width: 620)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: settings.bubblesEnabled)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: settings.displayMode)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: stickyTab)
    }

    // MARK: Header with Live Preview

    private var headerSection: some View {
        HStack(spacing: 18) {
            ZStack {
                if isStarsMode {
                    CosmicPreviewBackdrop()
                    StarFaceView(
                        entry: samplePreviewEntry,
                        type: CelestialMassResolver.resolvedType(for: samplePreviewEntry),
                        diameter: 48,
                        showTitle: false,
                        seed: StarMetrics.deterministicSeed(for: samplePreviewEntry.id)
                    )
                } else {
                    LiquidGlassStudioBackdrop(cellSize: 22)

                    if isStickiesMode {
                        StickyNoteCardView(
                            entry: samplePreviewEntry,
                            settings: settings,
                            noteState: StickyNoteState(),
                            isPreview: true
                        )
                        .frame(width: 156, height: 106)
                    } else {
                        BubbleFaceView(
                            state: BubbleRenderState(
                                entry: samplePreviewEntry,
                                colorHex: samplePreviewEntry.bubbleHex(fallback: settings.defaultColorHex),
                                opacity: settings.opacity,
                                diameter: 76,
                                displayFields: settings.bubbleDisplay
                            )
                        )
                    }
                }
            }
            .frame(width: isStickiesMode ? 176 : 96, height: isStickiesMode ? 124 : 96)
            .environment(\.colorScheme, isStarsMode ? .dark : .light)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.quaternary, lineWidth: 1)
            )
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(isStarsMode ? "Star Mode" : (isStickiesMode ? "Desktop Stickies" : "Desktop Bubbles"))
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(isStarsMode
                     ? "Tasks float on your desktop as real-world celestial bodies interacting through Newtonian gravity and Keplerian orbits — heavier tasks draw lighter ones into orbit."
                     : (isStickiesMode
                        ? "Customize your global sticky note defaults below — changes preview live on the left and apply immediately on your desktop."
                        : "Stick tasks, exams, and memos onto your desktop as translucent glass bubbles that collide, cohere to screen edges, and grow as deadlines approach."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    // MARK: Master Switch, Style Mode & Window Layering

    private var masterAndLayerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Desktop Style")
                        .font(.headline)
                    Text("Choose floating glass bubbles, customizable sticky notes, or Star Mode celestial orbits.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Picker("Desktop Style", selection: binding(\.displayMode)) {
                    ForEach(DesktopDisplayMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Desktop display mode")
            }

            Divider()

            HStack(alignment: .center, spacing: 12) {
                Toggle(isOn: binding(\.bubblesEnabled)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isStarsMode ? "Show Star Mode" : (isStickiesMode ? "Show Desktop Stickies" : "Show Desktop Bubbles"))
                            .font(.callout.weight(.medium))
                        Text(pinnedStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                if settings.bubblesEnabled && !store.pinnedEntries.isEmpty {
                    Button {
                        NotificationCenter.default.post(name: BubbleAppNotification.arrangeBubbles, object: nil)
                    } label: {
                        Label(
                            isStarsMode ? "Re-orbit" : (isStickiesMode ? "Rearrange Stickies" : "Tidy"),
                            systemImage: isStarsMode ? "arrow.triangle.2.circlepath" : (isStickiesMode ? "rectangle.3.group" : "sparkles.rectangle.stack")
                        )
                        .font(.caption.weight(.medium))
                    }
                    .controlSize(.small)
                    .help(isStarsMode
                          ? "Re-establish stable Keplerian orbits"
                          : (isStickiesMode
                             ? "Automatically resize and arrange desktop stickies by priority and deadline"
                             : "Arrange active desktop bubbles neatly in the top-right corner"))
                }
            }

            Divider()

            Toggle(isOn: binding(\.floatAboveWindows)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Float Above Open Windows")
                        .font(.callout.weight(.medium))
                    Text(isStarsMode
                         ? "When off, celestial bodies float directly on your desktop wallpaper behind app windows."
                         : (isStickiesMode
                            ? "When off, sticky notes sit on your desktop wallpaper behind app windows."
                            : "When off, bubbles sit directly on your desktop wallpaper behind app windows."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .disabled(!settings.bubblesEnabled)
            .opacity(settings.bubblesEnabled ? 1 : 0.5)
        }
        .padding(14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07))
        )
    }

    private var pinnedStatusText: String {
        let count = store.pinnedEntries.count
        if count == 0 {
            return "Nothing pinned yet — click the pin icon on any open entry row."
        }
        if isStarsMode {
            let noun = count == 1 ? "celestial body" : "celestial bodies"
            return "\(count) \(noun) in orbit."
        }
        let noun = isStickiesMode ? (count == 1 ? "sticky" : "stickies") : (count == 1 ? "bubble" : "bubbles")
        return "\(count) \(noun) pinned on your desktop."
    }

    // MARK: Appearance Customization

    private var appearanceCard: some View {
        sectionBox(title: "Appearance") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Default Glass Tint")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text(BubbleColor.displayName(for: settings.defaultColorHex))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 9) {
                        ForEach(BubbleColor.swatches) { swatch in
                            swatchButton(
                                hex: swatch.hex,
                                label: swatch.name,
                                isSelected: settings.defaultColorHex == swatch.hex
                            ) {
                                settingsStore.setDefaultColor(swatch.hex)
                            }
                        }
                        Spacer(minLength: 4)
                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { BubbleColor.color(settings.defaultColorHex) },
                                set: { picked in
                                    if let hex = BubbleColor.hex(from: picked) {
                                        settingsStore.setDefaultColor(hex)
                                    }
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                        .help("Choose a custom bubble color")
                        .accessibilityLabel("Custom default bubble color")
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Glass Opacity")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text("\(Int((settings.opacity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text("Crystal")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: binding(\.opacity),
                            in: BubbleSettings.opacityRange
                        )
                        .accessibilityLabel("Glass opacity")
                        Text("Tinted")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Base Bubble Size")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text("\(Int(settings.baseDiameter.rounded())) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text("Compact")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: binding(\.baseDiameter),
                            in: BubbleSettings.baseDiameterRange
                        )
                        .accessibilityLabel("Base bubble size")
                        Text("Large")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    // MARK: Sticky Notes Customization Cards

    private var stickyPresetsCard: some View {
        sectionBox(title: "Quick Style Presets") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Start with a curated look, then fine-tune any detail below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                WrapLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(StickyPreset.presets) { preset in
                        let isActive = preset.matches(settings.sticky)
                        Button {
                            settingsStore.update { draft in
                                preset.apply(to: &draft.sticky)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(BubbleColor.color(preset.colorHex))
                                    .frame(width: 12, height: 12)
                                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 0.7))
                                Text(preset.name)
                                    .font(.caption.weight(.medium))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .foregroundStyle(isActive ? Color.accentColor : Color.primary)
                            .background(
                                isActive ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    isActive ? Color.accentColor : Color.primary.opacity(0.12),
                                    lineWidth: isActive ? 1.3 : 0.8
                                )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    private var stickyColorAndOpacityCard: some View {
        sectionBox(title: "Color & Transparency") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Default Sticky Color")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text("\(StickyColor.displayName(for: settings.sticky.defaultColorHex)) · \(settings.sticky.defaultColorHex)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 9) {
                        ForEach(StickyColor.swatches) { swatch in
                            swatchButton(
                                hex: swatch.hex,
                                label: swatch.name,
                                isSelected: settings.sticky.defaultColorHex == swatch.hex
                            ) {
                                settingsStore.setStickyDefaultColor(swatch.hex)
                            }
                        }
                        Spacer(minLength: 4)
                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { BubbleColor.color(settings.sticky.defaultColorHex) },
                                set: { picked in
                                    if let hex = BubbleColor.hex(from: picked) {
                                        settingsStore.setStickyDefaultColor(hex)
                                    }
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                        .help("Choose any custom sticky color")
                        .accessibilityLabel("Custom default sticky color")
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Transparency")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text("\(Int((settings.sticky.opacity * 100).rounded()))%")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text("Transparent")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: binding(\.sticky.opacity),
                            in: StickySettings.opacityRange
                        )
                        .accessibilityLabel("Sticky transparency")
                        Text("Solid")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        ForEach([0.25, 0.50, 0.75, 0.90, 1.00], id: \.self) { level in
                            let selected = abs(settings.sticky.opacity - level) < 0.02
                            Button {
                                settingsStore.update { $0.sticky.opacity = level }
                            } label: {
                                Text("\(Int(level * 100))%")
                                    .font(.caption2.weight(.medium).monospacedDigit())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .background(
                                        selected ? Color.accentColor : Color.primary.opacity(0.06),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    private var stickySurfaceAndDepthCard: some View {
        sectionBox(title: "Surface Material & Depth") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Surface Material")
                        .font(.callout.weight(.medium))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(StickySurfaceStyle.allCases) { style in
                            let selected = settings.sticky.surfaceStyle == style
                            Button {
                                settingsStore.update { $0.sticky.surfaceStyle = style }
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: style.symbol)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(style.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text(style.subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(
                                            selected ? Color.accentColor : Color.primary.opacity(0.10),
                                            lineWidth: selected ? 1.4 : 0.8
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if settings.sticky.surfaceStyle == .translucent {
                    Divider()
                    featureToggle(
                        title: "Frosted Backdrop Blur",
                        detail: "Blurs desktop icons and windows behind translucent sticky notes.",
                        keyPath: \.sticky.backdropBlurEnabled
                    )
                }

                Divider()

                featureToggle(
                    title: "Subtle Hairline Border",
                    detail: "Adds a crisp 1 pt edge around each note to separate overlapping stickies.",
                    keyPath: \.sticky.showBorder
                )

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Drop Shadow")
                            .font(.callout.weight(.medium))
                        Text("Controls elevation depth above your wallpaper.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Drop Shadow", selection: binding(\.sticky.shadowStyle)) {
                        ForEach(StickyShadowStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 210)
                }
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    private var stickyFontAndSizeCard: some View {
        sectionBox(title: "Font & Text Size") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Font Style")
                        .font(.callout.weight(.medium))
                    HStack(spacing: 8) {
                        ForEach(StickyFontStyle.allCases) { style in
                            let selected = settings.sticky.fontStyle == style
                            Button {
                                settingsStore.update { $0.sticky.fontStyle = style }
                            } label: {
                                VStack(spacing: 3) {
                                    Text("Aa")
                                        .font(style.font(size: 16, weight: .semibold))
                                        .foregroundStyle(selected ? Color.accentColor : Color.primary)
                                    Text(style.title)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(
                                            selected ? Color.accentColor : Color.primary.opacity(0.10),
                                            lineWidth: selected ? 1.4 : 0.8
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Font Size")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text("\(Int(settings.sticky.fontSize.rounded())) pt")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text("Small (11 pt)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: binding(\.sticky.fontSize),
                            in: StickySettings.fontSizeRange,
                            step: 1
                        )
                        Text("Large (24 pt)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    private var stickyInkAndLinesCard: some View {
        sectionBox(title: "Ink Contrast & Paper Lines") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ink Color")
                                .font(.callout.weight(.medium))
                            Text("Auto picks dark or light text based on note brightness.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("Ink Color", selection: binding(\.sticky.inkMode)) {
                            ForEach(StickyInkMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()

                        if settings.sticky.inkMode == .custom {
                            ColorPicker(
                                "",
                                selection: Binding(
                                    get: { BubbleColor.color(settings.sticky.customInkColorHex) },
                                    set: { picked in
                                        if let hex = BubbleColor.hex(from: picked) {
                                            settingsStore.update { $0.sticky.customInkColorHex = hex }
                                        }
                                    }
                                ),
                                supportsOpacity: false
                            )
                            .labelsHidden()
                            .help("Choose custom text color")
                        }
                    }
                }

                Divider()

                featureToggle(
                    title: "Ruled Notebook Lines",
                    detail: "Draws subtle horizontal writing lines inside the notes body.",
                    keyPath: \.sticky.ruledLinesEnabled
                )
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    private var stickyShapeAndLayoutCard: some View {
        sectionBox(title: "Shape, Size & Behavior") {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Corner Radius")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text("\(Int(settings.sticky.cornerRadius.rounded())) pt")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text("Sharp (0 pt)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: binding(\.sticky.cornerRadius),
                            in: StickySettings.cornerRadiusRange,
                            step: 1
                        )
                        Text("Rounded (24 pt)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Default Width")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text("\(Int(settings.sticky.defaultWidth.rounded())) pt")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text("Compact")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: binding(\.sticky.defaultWidth),
                            in: StickySettings.widthRange,
                            step: 4
                        )
                        Text("Wide")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Default Height")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text("\(Int(settings.sticky.defaultHeight.rounded())) pt")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text("Short")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Slider(
                            value: binding(\.sticky.defaultHeight),
                            in: StickySettings.heightRange,
                            step: 4
                        )
                        Text("Tall")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Header Bar")
                            .font(.callout.weight(.medium))
                        Text(headerStyleDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Header Bar", selection: binding(\.sticky.headerStyle)) {
                        ForEach(StickyHeaderStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }

                Divider()

                featureToggle(
                    title: "Magnetic Snap to Screen Edges & Stickies",
                    detail: "Gently aligns sticky notes to screen margins and nearby notes on release (hold Option to bypass).",
                    keyPath: \.sticky.snapToEdgesEnabled
                )

                if settings.bubblesEnabled && !store.pinnedEntries.isEmpty {
                    Divider()
                    HStack {
                        Text("Automatically resize and position unlocked desktop stickies by priority and deadline.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            NotificationCenter.default.post(name: BubbleAppNotification.arrangeBubbles, object: nil)
                        } label: {
                            Label("Rearrange Stickies", systemImage: "rectangle.3.group")
                                .font(.caption.weight(.medium))
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    private var headerStyleDescription: String {
        switch settings.sticky.headerStyle {
        case .classic: "Classic shaded title bar with crisp divider line."
        case .subtle: "Blend title seamlessly into the note with a faint hairline."
        case .hoverOnly: "Hide title bar shading until your cursor hovers."
        }
    }

    private var stickyContentFieldsCard: some View {
        sectionBox(title: "Visible Note Details") {
            VStack(alignment: .leading, spacing: 10) {
                featureToggle(
                    title: "Inline Editable Notes",
                    detail: "Click inside any desktop sticky note to type and edit notes directly.",
                    keyPath: \.sticky.showNotes
                )
                Divider()
                featureToggle(
                    title: "Due Date Badge",
                    detail: "Show due date and overdue countdown pills.",
                    keyPath: \.sticky.showDueDate
                )
                Divider()
                featureToggle(
                    title: "Subject & Tags",
                    detail: "Display subject name and tags below the title.",
                    keyPath: \.sticky.showMetadata
                )
                Divider()
                featureToggle(
                    title: "Priority Dot",
                    detail: "Highlight high-priority tasks and summative exams.",
                    keyPath: \.sticky.showPriority
                )
                Divider()
                featureToggle(
                    title: "Quick-Complete Checkbox",
                    detail: "Check off tasks directly from the sticky header.",
                    keyPath: \.sticky.showCompleteButton
                )
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    private var stickyPerNoteTipAndReset: some View {
        HStack(spacing: 10) {
            Image(systemName: "paintpalette")
                .font(.caption)
                .foregroundStyle(Color.accentColor)
            if stickyStateStore.hasAnyVisualOverrides {
                let count = stickyStateStore.customizedStickyCount
                Text("\(count) \(count == 1 ? "sticky note has" : "sticky notes have") custom per-note styling.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset Custom Styles") {
                    stickyStateStore.resetAllVisualOverrides()
                }
                .controlSize(.small)
            } else {
                Text("Tip: Hover any sticky note and click the palette button (or right-click) to customize that note individually.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: Bubble Content Fields

    private var bubbleContentCard: some View {
        sectionBox(title: "Bubble Content") {
            VStack(alignment: .leading, spacing: 11) {
                Text("By default, bubbles display only the task title. Short-click any bubble to lock it in place and open its detail card.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                featureToggle(
                    title: "Subject & Type",
                    detail: "Show the subject or entry type above the title.",
                    keyPath: \.bubbleDisplay.showSubject
                )
                Divider()
                featureToggle(
                    title: "Due Date Badge",
                    detail: "Show due date and overdue countdown pills on the bubble.",
                    keyPath: \.bubbleDisplay.showDueDate
                )
                Divider()
                featureToggle(
                    title: "Priority Dot",
                    detail: "Show a red indicator dot for high-priority tasks and summative exams.",
                    keyPath: \.bubbleDisplay.showPriority
                )
                Divider()
                featureToggle(
                    title: "Tags",
                    detail: "Show task tags below the title on the bubble.",
                    keyPath: \.bubbleDisplay.showTags
                )
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    // MARK: Optional Behavior Toggles (All ON by Default)

    private var behaviorCard: some View {
        sectionBox(title: "Behavior & Dynamics") {
            VStack(alignment: .leading, spacing: 11) {
                featureToggle(
                    title: "Edge Cohesion",
                    detail: "Bubbles flatten with liquid-film menisci against screen edges and neighboring bubbles, detaching cleanly when pulled away.",
                    keyPath: \.edgeCohesionEnabled
                )
                Divider()
                featureToggle(
                    title: "Grow Near Deadline",
                    detail: "Bubbles expand smoothly within 7 days of their due date and reach peak size when due or overdue.",
                    keyPath: \.deadlineGrowthEnabled
                )
                Divider()
                featureToggle(
                    title: "High Priority Larger",
                    detail: "High-priority entries and Summative exams display 22% larger.",
                    keyPath: \.highPriorityLargerEnabled
                )
                Divider()
                featureToggle(
                    title: "2D Physics & Collisions",
                    detail: "Drag or flick a bubble into others for elastic momentum transfer and screen-border bounce.",
                    keyPath: \.physicsEnabled
                )
                Divider()
                featureToggle(
                    title: "Gravity & Device Incline",
                    detail: "Tilting your Mac or the Virtual Tilt Pad below pulls bubbles toward the lower side.",
                    keyPath: \.gravityEnabled
                )
                Divider()
                featureToggle(
                    title: "Wooden Stick",
                    detail: "When a pinned task is ticked complete, its bubble stays marked with a red dot and the wooden stick appears in the top-left corner. Launch the stick to pierce completed bubbles — incomplete bubbles deflect it harmlessly.",
                    keyPath: \.woodenStickEnabled
                )
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    // MARK: Star Mode Settings Cards

    private var starSystemsCard: some View {
        let multiBinding = Binding<Bool>(
            get: { settings.star.multiSystemEnabled },
            set: { newValue in
                settingsStore.update {
                    $0.star.multiSystemEnabled = newValue
                    if newValue { $0.star.slingshotModeEnabled = false }
                }
            }
        )
        let slingshotBinding = Binding<Bool>(
            get: { settings.star.slingshotModeEnabled },
            set: { newValue in
                settingsStore.update {
                    $0.star.slingshotModeEnabled = newValue
                    if newValue { $0.star.multiSystemEnabled = false }
                }
            }
        )
        return sectionBox(title: "Star Systems") {
            VStack(alignment: .leading, spacing: 11) {
                Toggle(isOn: slingshotBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gravity Slingshot Mode")
                            .font(.callout.weight(.medium))
                        Text("Heavy tasks form gravity wells while lighter tasks line up behind the movable launch point, follow the recommended fastest slingshot arc, display live km flight distance, and return automatically to the queue. Drag the \"发射点\" handle to reposition the launcher anytime.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)

                Divider()

                Toggle(isOn: multiBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Multi-System Mode")
                            .font(.callout.weight(.medium))
                        Text("Partition pinned tasks into independent star systems with zero gravity between systems. Drag any star to move its entire system as a unit.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)

                if settings.star.multiSystemEnabled && !settings.star.slingshotModeEnabled {
                    Divider()
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Group Systems By")
                                .font(.callout.weight(.medium))
                            Text("Tasks inside each system are ranked by mass — the heaviest task sits at the center while lighter ones orbit around it.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Picker("Group Systems By", selection: binding(\.star.systemGrouping)) {
                            ForEach(StarSystemGrouping.allCases) { grouping in
                                Text(grouping.displayName).tag(grouping)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    private var starPhysicsAndOrbitsCard: some View {
        sectionBox(title: "Physics & Orbits") {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Gravity & Orbital Speed")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text(String(format: "%.2f×", settings.star.gravityScale))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: binding(\.star.gravityScale),
                        in: StarSettings.gravityScaleRange
                    )
                    Text("Scales the Newtonian gravitational constant G — stronger gravity produces tighter, faster orbits.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Orbit Spacing")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text(String(format: "%.2f×", settings.star.orbitSpacingScale))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: binding(\.star.orbitSpacingScale),
                        in: StarSettings.orbitSpacingScaleRange
                    )
                    Text("Expands orbital radii across the full desktop width so celestial bodies and labels stay clearly separated.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Celestial Body Size")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text("\(Int(settings.star.baseBodyDiameter.rounded())) pt")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: binding(\.star.baseBodyDiameter),
                        in: StarSettings.baseBodyDiameterRange
                    )
                }

                Divider()

                featureToggle(
                    title: "Show Orbit Trails",
                    detail: "Draw luminous fading trails behind moving celestial bodies and a trajectory preview while dragging.",
                    keyPath: \.star.showOrbitTrails
                )

                Divider()

                featureToggle(
                    title: "Show Celestial Class & Mass",
                    detail: "Display each body's astronomical type and real-world mass below its task title.",
                    keyPath: \.star.showCelestialClass
                )

                Divider()

                featureToggle(
                    title: "Collision Explosion Particles",
                    detail: "Emit luminous explosion particles during high-speed celestial impacts. Turn off for clean elastic bounces with no particle effects.",
                    keyPath: \.star.collisionExplosionsEnabled
                )

                if settings.bubblesEnabled && !store.pinnedEntries.isEmpty {
                    Divider()
                    HStack {
                        Text(settings.star.slingshotModeEnabled
                             ? "Reset gravity wells, return the launch point to default, and line up all projectiles."
                             : "Reset all pinned bodies into balanced zero-momentum Keplerian orbits.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            NotificationCenter.default.post(name: BubbleAppNotification.arrangeBubbles, object: nil)
                        } label: {
                            Label(
                                settings.star.slingshotModeEnabled ? "Reset Slingshot Arena" : "Re-establish Stable Orbits",
                                systemImage: "arrow.triangle.2.circlepath"
                            )
                            .font(.caption.weight(.medium))
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .disabled(!settings.bubblesEnabled)
        .opacity(settings.bubblesEnabled ? 1 : 0.5)
    }

    private var starMassHierarchyCard: some View {
        let columns = [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ]
        return sectionBox(title: "Celestial Mass Hierarchy") {
            VStack(alignment: .leading, spacing: 10) {
                Text("In Auto mode, Memo matches higher-priority and closer-deadline tasks to heavier real-world celestial bodies (ordered lightest → heaviest). Right-click any body or edit its entry to choose a custom appearance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(CelestialBodyType.allCases) { body in
                        HStack(spacing: 8) {
                            ZStack {
                                CosmicPreviewBackdrop()
                                StarFaceView(
                                    entry: Entry(title: body.title),
                                    type: body,
                                    diameter: 22,
                                    showTitle: false,
                                    seed: StarMetrics.deterministicSeed(for: body.rawValue)
                                )
                            }
                            .frame(width: 38, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(BubbleColor.color(body.accentHex).opacity(0.32), lineWidth: 0.7)
                            )

                            VStack(alignment: .leading, spacing: 1) {
                                Text(body.chineseName)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text(body.title)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text(body.realWorldMassLabel)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(6)
                        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: Footer

    private var footerBar: some View {
        HStack {
            Button("Reset to Defaults") {
                settingsStore.reset()
                tiltProvider.resetCalibration()
                tiltProvider.syncVirtualTilt(from: settingsStore.settings)
            }
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 15)
    }

    // MARK: Shared Builders

    private func binding<T>(_ keyPath: WritableKeyPath<BubbleSettings, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { newValue in
                settingsStore.update { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private func sectionBox<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        BubbleSectionBox(title: title, content: content)
    }

    private func featureToggle(
        title: String,
        detail: String,
        keyPath: WritableKeyPath<BubbleSettings, Bool>
    ) -> some View {
        Toggle(isOn: binding(keyPath)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
    }
}

// MARK: - Isolated Tilt Control Card (Limits Live 50–100 Hz Sensor Updates to This Card)

private struct BubbleSectionBox<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(14)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07))
            )
        }
    }
}

private struct BubbleTiltControlCard: View {
    @ObservedObject var settingsStore: BubbleSettingsStore
    @ObservedObject var tiltProvider: BubbleTiltProvider

    private var settings: BubbleSettings { settingsStore.settings }

    var body: some View {
        let tiltActive = settings.bubblesEnabled && settings.physicsEnabled && settings.gravityEnabled
        let isLiveHardware = (tiltProvider.source == .hardwareSensor)
        BubbleSectionBox(title: "Incline & Tilt Control") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: tiltProvider.isHardwareTiltAvailable ? "gyroscope" : "level")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tiltProvider.source.title)
                            .font(.callout.weight(.semibold))
                        Text(tiltProvider.source.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if tiltProvider.hasHardwareSensor {
                        Picker("", selection: Binding(
                            get: { settings.preferVirtualTilt },
                            set: { newValue in
                                settingsStore.update { $0.preferVirtualTilt = newValue }
                            }
                        )) {
                            Text("MacBook Sensor").tag(false)
                            Text("Virtual Pad").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                        .fixedSize()
                        .accessibilityLabel("Tilt input source")
                    }
                }

                HStack(alignment: .center, spacing: 20) {
                    VirtualTiltPadView(
                        tiltX: isLiveHardware ? Double(tiltProvider.gravityVector.dx) : settings.virtualTiltX,
                        tiltY: isLiveHardware ? Double(tiltProvider.gravityVector.dy) : settings.virtualTiltY,
                        accentColor: BubbleColor.color(settings.defaultColorHex),
                        isInteractive: !isLiveHardware
                    ) { newX, newY in
                        applyVirtualTilt(dx: newX, dy: newY)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Current Incline")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(tiltReadoutText)
                                .font(.callout.weight(.semibold).monospacedDigit())
                        }

                        if isLiveHardware {
                            Text("Level Calibration")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                Button("Set Flat Here") {
                                    tiltProvider.calibrateFlat()
                                }
                                .controlSize(.small)

                                Button("Reset Level") {
                                    tiltProvider.resetCalibration()
                                }
                                .controlSize(.small)
                                .disabled(!tiltProvider.isCalibrated)
                            }

                            Text("Useful if your MacBook sits on an angled stand.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("Quick Tilt Presets")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            WrapLayout(spacing: 6, lineSpacing: 6) {
                                tiltPresetPill("Flat (0°)", dx: 0, dy: 0,
                                               active: settings.virtualTiltStrength < 0.02)
                                tiltPresetPill("Down", dx: 0, dy: -0.42,
                                               active: isNearPreset(dx: 0, dy: -0.42))
                                tiltPresetPill("Left", dx: -0.42, dy: 0,
                                               active: isNearPreset(dx: -0.42, dy: 0))
                                tiltPresetPill("Right", dx: 0.42, dy: 0,
                                               active: isNearPreset(dx: 0.42, dy: 0))
                                tiltPresetPill("Up", dx: 0, dy: 0.42,
                                               active: isNearPreset(dx: 0, dy: 0.42))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .disabled(!tiltActive)
        .opacity(tiltActive ? 1 : 0.48)
    }

    private var tiltReadoutText: String {
        if tiltProvider.source == .hardwareSensor {
            let gv = tiltProvider.gravityVector
            guard hypot(gv.dx, gv.dy) >= 0.015 else {
                return "Flat · 0° (Weightless)"
            }
            let compass = compassDirection(dx: Double(gv.dx), dy: Double(gv.dy))
            let deg = max(1, Int(tiltProvider.tiltAngleDegrees.rounded()))
            return "\(compass) · \(deg)°"
        }

        let strength = settings.virtualTiltStrength
        guard strength >= 0.02 else {
            return "Flat · 0° (Weightless)"
        }
        let pct = Int((strength * 100).rounded())
        let compass = compassDirection(dx: settings.virtualTiltX, dy: settings.virtualTiltY)
        return "\(compass) · \(pct)% incline"
    }

    private func compassDirection(dx: Double, dy: Double) -> String {
        var deg = atan2(dy, dx) * 180.0 / .pi
        if deg < 0 { deg += 360.0 }
        switch deg {
        case 337.5...360, 0..<22.5: return "Right"
        case 22.5..<67.5: return "Up-Right"
        case 67.5..<112.5: return "Up"
        case 112.5..<157.5: return "Up-Left"
        case 157.5..<202.5: return "Left"
        case 202.5..<247.5: return "Down-Left"
        case 247.5..<292.5: return "Down"
        default: return "Down-Right"
        }
    }

    private func isNearPreset(dx: Double, dy: Double) -> Bool {
        hypot(settings.virtualTiltX - dx, settings.virtualTiltY - dy) < 0.08
    }

    private func tiltPresetPill(_ title: String, dx: Double, dy: Double, active: Bool) -> some View {
        Button {
            applyVirtualTilt(dx: dx, dy: dy)
        } label: {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(active ? Color.white : Color.primary)
                .background(
                    active ? Color.accentColor : Color.primary.opacity(0.06),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(active ? Color.accentColor : Color.primary.opacity(0.12))
                )
        }
        .buttonStyle(.plain)
    }

    private func applyVirtualTilt(dx: Double, dy: Double) {
        settingsStore.update { $0.setVirtualTilt(dx: dx, dy: dy) }
        tiltProvider.syncVirtualTilt(from: settingsStore.settings)
    }
}

// MARK: - Interactive 2D Spirit-Level Virtual Tilt Pad

/// Draggable 2D circular tilt pad with correct screen-to-SwiftUI Y-axis mapping:
/// dragging the puck toward the bottom of the circle pulls desktop bubbles downward.
struct VirtualTiltPadView: View {
    let tiltX: Double   // +x right (-1...1)
    let tiltY: Double   // +y up in Cocoa screen space (-1...1)
    let accentColor: Color
    var isInteractive: Bool = true
    let onChange: (Double, Double) -> Void

    private let diameter: CGFloat = 128
    private let maxTravel: CGFloat = 46

    var body: some View {
        // Flip Y for SwiftUI display (+y is down in SwiftUI, +y is up in Cocoa screen space)
        let puckX = CGFloat(tiltX) * maxTravel
        let puckY = CGFloat(-tiltY) * maxTravel

        ZStack {
            Circle()
                .fill(Color.primary.opacity(0.05))
            Circle()
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)

            // Inner reference ring (50% tilt)
            Circle()
                .strokeBorder(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(width: maxTravel, height: maxTravel)

            // Crosshairs
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: diameter - 20, height: 1)
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 1, height: diameter - 20)

            // Gravity vector tether line
            Path { path in
                let center = CGPoint(x: diameter * 0.5, y: diameter * 0.5)
                path.move(to: center)
                path.addLine(to: CGPoint(x: center.x + puckX, y: center.y + puckY))
            }
            .stroke(accentColor.opacity(0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round))

            // Glass tilt puck (live indicator or draggable control)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            .white.opacity(0.9),
                            accentColor
                        ],
                        center: .topLeading,
                        startRadius: 1,
                        endRadius: 18
                    )
                )
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1.2))
                .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                .offset(x: puckX, y: puckY)
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .allowsHitTesting(isInteractive)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard isInteractive else { return }
                    let center = CGPoint(x: diameter * 0.5, y: diameter * 0.5)
                    let dxView = value.location.x - center.x
                    let dyView = value.location.y - center.y
                    var nx = Double(dxView / maxTravel)
                    // Invert Y so pulling down on the pad tilts downward (-y in Cocoa screen space)
                    var ny = Double(-dyView / maxTravel)
                    let mag = hypot(nx, ny)
                    if mag < 0.07 {
                        nx = 0
                        ny = 0
                    } else if mag > 1.0 {
                        nx /= mag
                        ny /= mag
                    }
                    onChange(nx, ny)
                }
        )
        .help(isInteractive
              ? "Drag anywhere on the pad to tilt gravity, or click the center to level (0°)"
              : "Live MacBook spirit-level indicator — tilt your MacBook to move bubbles")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isInteractive ? "2D Virtual Tilt Pad" : "MacBook Tilt Indicator")
        .accessibilityValue(hypot(tiltX, tiltY) < 0.02 ? "Flat, 0 degrees" : "Tilted")
    }
}

// MARK: - Swatch Button Helper

func swatchButton(
    hex: String,
    label: String,
    size: CGFloat = 24,
    isSelected: Bool,
    action: @escaping () -> Void
) -> some View {
    let isClear = BubbleColor.isClear(hex)
    return Button(action: action) {
        Group {
            if isClear {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white,
                                Color(red: 0.85, green: 0.89, blue: 0.94),
                                Color(red: 0.74, green: 0.79, blue: 0.86)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Circle()
                            .fill(.white.opacity(0.85))
                            .frame(width: size * 0.28, height: size * 0.28)
                            .offset(x: -size * 0.16, y: -size * 0.16)
                            .blur(radius: 0.6)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(Color(red: 0.56, green: 0.61, blue: 0.68).opacity(0.65), lineWidth: 0.9)
                    )
            } else {
                Circle()
                    .fill(BubbleColor.color(hex))
                    .overlay(
                        Circle()
                            .strokeBorder(.white.opacity(0.55), lineWidth: 0.9)
                    )
            }
        }
        .frame(width: size, height: size)
        .overlay(
            Circle()
                .strokeBorder(isSelected ? Color.primary : .clear, lineWidth: 2)
                .padding(-3)
        )
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .help(label)
    .accessibilityLabel(label + (isSelected ? ", selected" : ""))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
}

// MARK: - Architectural Liquid Glass Studio Grid Backdrop

struct LiquidGlassStudioBackdrop: View {
    var cellSize: CGFloat = 22

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.43, green: 0.47, blue: 0.52),
                    Color(red: 0.54, green: 0.57, blue: 0.63),
                    Color(red: 0.46, green: 0.50, blue: 0.56)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Canvas { context, size in
                var path = Path()
                var x = cellSize * 0.5
                while x < size.width {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    x += cellSize
                }
                var y = cellSize * 0.5
                while y < size.height {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    y += cellSize
                }
                context.stroke(path, with: .color(.black.opacity(0.14)), lineWidth: 0.6)
            }
        }
    }
}

// MARK: - Per-Entry Bubble Color Sheet

struct BubbleColorPicker: View {
    let entry: Entry
    let defaultHex: String
    var isStickyMode: Bool = false
    let onPick: (String?) -> Void
    @Environment(\.dismiss) private var dismiss

    private var activeOverride: String? {
        BubbleColor.normalize(entry.bubbleColorHex)
    }

    private var swatches: [BubbleColor.Swatch] {
        isStickyMode ? StickyColor.swatches : BubbleColor.swatches
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isStickyMode ? "Sticky Color" : "Bubble Color")
                .font(.headline)
            Text(entry.title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            WrapLayout(spacing: 9, lineSpacing: 9) {
                ForEach(swatches) { swatch in
                    swatchButton(
                        hex: swatch.hex,
                        label: swatch.name,
                        size: 26,
                        isSelected: activeOverride == swatch.hex
                    ) {
                        onPick(swatch.hex)
                        dismiss()
                    }
                }
                ColorPicker(
                    "",
                    selection: Binding(
                        get: { BubbleColor.color(activeOverride ?? defaultHex) },
                        set: { picked in
                            if let hex = BubbleColor.hex(from: picked) {
                                onPick(hex)
                            }
                        }
                    ),
                    supportsOpacity: false
                )
                .labelsHidden()
                .help("Choose any custom color")
            }

            Divider()

            HStack {
                Button("Use Default Color") {
                    onPick(nil)
                    dismiss()
                }
                .disabled(activeOverride == nil)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 295)
    }
}

// MARK: - Live Bubble Preview Card for EntryEditor

struct BubblePreviewBadge: View {
    let entry: Entry
    let settings: BubbleSettings

    var body: some View {
        let computedDiameter = BubbleSizing.diameter(for: entry, settings: settings)
        let colorHex = entry.bubbleHex(fallback: settings.defaultColorHex)
        HStack(spacing: 12) {
            ZStack {
                LiquidGlassStudioBackdrop(cellSize: 18)
                    .frame(width: 56, height: 56)
                    .clipShape(Circle())
                BubbleFaceView(
                    state: BubbleRenderState(
                        entry: entry,
                        colorHex: colorHex,
                        opacity: settings.opacity,
                        diameter: 48,
                        displayFields: settings.bubbleDisplay
                    )
                )
            }
            .environment(\.colorScheme, .light)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.isEmpty ? "Untitled bubble" : entry.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text("\(Int(computedDiameter.rounded())) pt desktop bubble · \(BubbleColor.displayName(for: entry.bubbleColorHex))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Desktop bubble preview, \(Int(computedDiameter.rounded())) points")
    }
}
