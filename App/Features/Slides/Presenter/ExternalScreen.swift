import Observation
import SwiftUI
import UIKit

/// The second screen: a cable, AirPlay or a projector. While a slideshow runs, it shows only the slide.
@MainActor
@Observable
final class ExternalScreen {
    static let shared = ExternalScreen()

    /// What it shows. Nil: iOS shows the same as on the device.
    var show: PresenterModel? {
        didSet { window?.isHidden = show == nil }
    }

    var pictures: SlidePictures?
    private(set) var isConnected = false
    @ObservationIgnored private var window: UIWindow?

    fileprivate func connect(_ scene: UIWindowScene) {
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: ExternalSlideView(screen: self))
        window.isHidden = show == nil
        self.window = window
        isConnected = true
    }

    fileprivate func disconnect() {
        window = nil
        isConnected = false
    }
}

/// Only there because iOS asks an object of this kind for the second screen.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowExternalDisplayNonInteractive {
            configuration.delegateClass = ExternalSceneDelegate.self
        }
        return configuration
    }
}

final class ExternalSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let scene = scene as? UIWindowScene { ExternalScreen.shared.connect(scene) }
    }

    func sceneDidDisconnect(_ scene: UIScene) { ExternalScreen.shared.disconnect() }
}

private struct ExternalSlideView: View {
    let screen: ExternalScreen

    var body: some View {
        ZStack {
            Color.black
            if let show = screen.show, let pictures = screen.pictures {
                PresentedSlide(show: show, slide: show.slide, pictures: pictures, isLive: true)
            }
        }
        .ignoresSafeArea()
    }
}
