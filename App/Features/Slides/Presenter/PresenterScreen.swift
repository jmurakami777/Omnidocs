import SlideCore
import SwiftUI

extension PresenterModel: Identifiable {}

/// The slideshow. On its own it covers the screen. With a second screen or on request, the speaker sees the notes, the
/// next slide and the time.
struct PresenterScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var hasSwitchControl
    @State private var showsButtons = true
    @State private var isDrawing = false
    @FocusState private var hasKeys: Bool
    let show: PresenterModel
    let pictures: SlidePictures

    private var screen: ExternalScreen { .shared }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if show.showsNotes { speaker } else { slide.ignoresSafeArea() }
            if showsButtons || show.showsNotes || show.tool != .none {
                VStack {
                    top
                    Spacer()
                    if !show.showsNotes { tools.padding(.bottom, 8) }
                }
                .padding(.horizontal)
            }
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden(!show.showsNotes)
        .persistentSystemOverlays(.hidden)
        .focusable()
        .focusEffectDisabled()
        .focused($hasKeys)
        .onKeyPress(keys: [.rightArrow, .downArrow, .space, .pageDown, .return]) { _ in turn(1) }
        .onKeyPress(keys: [.leftArrow, .upArrow, .pageUp, .delete]) { _ in turn(-1) }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
        .onAppear {
            hasKeys = true
            screen.pictures = pictures
            screen.show = show
            if screen.isConnected { show.showsNotes = true }
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            leaveScreen()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: screen.isConnected) { _, isConnected in if isConnected { show.showsNotes = true } }
        .task(id: showsButtons) {
            // They come back with a touch in the middle. Someone who cannot see or reach that keeps them.
            try? await Task.sleep(for: Self.untilHidden)
            if !Task.isCancelled, !hasVoiceOver, !hasSwitchControl { showsButtons = false }
        }
    }

    private static var untilHidden: Duration {
        #if DEBUG
        // The screen tests need seconds for each touch.
        if DemoFiles.isWanted { return .seconds(20) }
        #endif
        return .seconds(4)
    }

    private func close() {
        leaveScreen()
        dismiss()
    }

    /// Another window can have a show of its own there.
    private func leaveScreen() {
        if screen.show === show { screen.show = nil }
    }

    @discardableResult
    private func turn(_ step: Int) -> KeyPress.Result {
        // After the last slide the show is over.
        if !show.goOn(by: step), step > 0 { close() }
        return .handled
    }

    // MARK: The slide

    private var slide: some View {
        PresentedSlide(show: show, slide: show.slide, pictures: pictures, isLive: true)
            .overlay {
                GeometryReader { area in
                    Color.clear
                        .contentShape(.rect)
                        .gesture(touches(area.size))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityIdentifier("presented")
            .accessibilityAdjustableAction { turn($0 == .increment ? 1 : -1) }
    }

    private var spoken: String {
        let words = show.deck.scene(of: show.slide)?.texts.filter { !$0.isEmpty } ?? []
        return (["Slide \(show.index + 1) of \(show.slides.count)"] + words).joined(separator: ", ")
    }

    /// A tap or a swipe turns the page, unless the finger is the laser or the pen.
    private func touches(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { touch in
                let point = CGPoint(
                    x: touch.location.x / max(size.width, 1), y: touch.location.y / max(size.height, 1)
                )
                switch show.tool {
                case .none: break
                case .laser: show.laser = point
                case .pen:
                    show.draw(point, isNew: !isDrawing)
                    isDrawing = true
                }
            }
            .onEnded { touch in
                show.laser = nil
                isDrawing = false
                if show.tool == .none { end(touch, size) }
            }
    }

    private func end(_ touch: DragGesture.Value, _ size: CGSize) {
        let step = touch.translation
        if abs(step.width) > 40, abs(step.width) > abs(step.height) { return _ = turn(step.width < 0 ? 1 : -1) }
        guard hypot(step.width, step.height) < 12 else { return }
        let share = touch.location.x / max(size.width, 1)
        if share < 0.25 { turn(-1) } else if share > 0.6 { turn(1) } else { showsButtons.toggle() }
    }

    // MARK: Buttons

    private var top: some View {
        HStack(spacing: 16) {
            Button("End", systemImage: "xmark", action: close)
                .accessibilityIdentifier("show.end")
            Spacer()
            TimelineView(.periodic(from: show.start, by: 1)) { moment in
                Text(show.time(at: moment.date)).monospacedDigit()
            }
            .accessibilityLabel("Time")
            Text("\(show.index + 1) / \(show.slides.count)").monospacedDigit()
                .accessibilityIdentifier("show.place")
            Spacer()
            Button("Notes", systemImage: show.showsNotes ? "rectangle" : "text.below.photo") {
                show.showsNotes.toggle()
            }
            .accessibilityIdentifier("show.notes")
        }
        .labelStyle(.iconOnly)
        .font(.headline)
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.black.opacity(0.55), in: .capsule)
    }

    private var tools: some View {
        HStack(spacing: 6) {
            Button("Back", systemImage: "chevron.left") { turn(-1) }.disabled(show.index == 0)
                .accessibilityIdentifier("show.back")
            tool(.laser, "Laser", "smallcircle.filled.circle")
            tool(.pen, "Pen", "pencil.tip")
            if show.tool == .pen {
                ForEach([UInt32(0xE03131), 0xF2C14E, 0x2F9E44, 0x3B5BDB], id: \.self) { color in
                    Button { show.color = color } label: {
                        Circle().fill(Color(uiColor: UIColor(rgb: color)))
                            .stroke(.white, lineWidth: show.color == color ? 2 : 0)
                            .frame(width: 20, height: 20)
                    }
                    .accessibilityLabel("Colour of the pen")
                }
                Button("Undo", systemImage: "arrow.uturn.backward") { show.undoStroke() }
                    .disabled(show.drawn.isEmpty)
            }
            if !show.drawn.isEmpty {
                Button("Erase", systemImage: "eraser") { show.erase() }.accessibilityIdentifier("show.erase")
            }
            Button("Black screen", systemImage: show.isBlack ? "sun.max" : "moon.fill") { show.isBlack.toggle() }
            Button("Next", systemImage: "chevron.right") { turn(1) }
                .accessibilityIdentifier("show.next")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(PresenterButtonStyle())
        .padding(.horizontal, 8)
        .background(.black.opacity(0.55), in: .capsule)
    }

    private func tool(_ tool: PresenterModel.Tool, _ title: String, _ symbol: String) -> some View {
        Button(title, systemImage: symbol) { show.tool = show.tool == tool ? .none : tool }
            .background(show.tool == tool ? Color.white.opacity(0.3) : .clear, in: .circle)
            .accessibilityAddTraits(show.tool == tool ? .isSelected : [])
            .accessibilityIdentifier("show.\(title.lowercased())")
    }

    // MARK: For the speaker

    private var speaker: some View {
        GeometryReader { area in
            let isWide = area.size.width > area.size.height
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 12))
            layout {
                VStack(spacing: 10) {
                    slide.frame(maxHeight: isWide ? .infinity : area.size.width * 0.75)
                    tools
                }
                .frame(width: isWide ? area.size.width * 0.6 : nil)
                VStack(alignment: .leading, spacing: 12) {
                    if let next = show.next {
                        Text("Next").font(.caption).foregroundStyle(.secondary)
                        PresentedSlide(show: show, slide: next, pictures: pictures, isLive: false)
                            .frame(maxHeight: 130, alignment: .leading)
                            .accessibilityHidden(true)
                    }
                    ScrollView {
                        Text(show.notes.isEmpty ? "No notes for this slide" : show.notes)
                            .font(.title3)
                            .foregroundStyle(show.notes.isEmpty ? .secondary : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("show.words")
                    }
                }
            }
            .padding()
            // Below the line with the time.
            .padding(.top, 52)
        }
    }
}

private struct PresenterButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3)
            .foregroundStyle(.white.opacity(isEnabled ? (configuration.isPressed ? 0.5 : 1) : 0.35))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }
}
