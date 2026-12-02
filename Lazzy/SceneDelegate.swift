//
//  SceneDelegate.swift
//  Lazzy
//
//  Created by etudiant on 25/09/2026.
//

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?


    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        self.window = window
        // Le compte en ligne est obligatoire : sans jeton, on reste sur l'écran de bienvenue.
        if SessionStore.shared.isLoggedIn { showHome() } else { showWelcome() }
        window.makeKeyAndVisible()
        // Déconnexion ou jeton expiré (réponse 401) : retour à l'écran de bienvenue.
        NotificationCenter.default.addObserver(self, selector: #selector(sessionChanged), name: .lazzySessionChanged, object: nil)
    }

    private func showHome() {
        window?.rootViewController = UIStoryboard(name: "Main", bundle: nil).instantiateInitialViewController()
    }

    private func showWelcome() {
        window?.rootViewController = WelcomeViewController { [weak self] in self?.showHome() }
    }

    @objc private func sessionChanged() {
        if !SessionStore.shared.isLoggedIn, !(window?.rootViewController is WelcomeViewController) { showWelcome() }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        // Called as the scene is being released by the system.
        // This occurs shortly after the scene enters the background, or when its session is discarded.
        // Release any resources associated with this scene that can be re-created the next time the scene connects.
        // The scene may re-connect later, as its session was not necessarily discarded (see `application:didDiscardSceneSessions` instead).
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // Called when the scene has moved from an inactive state to an active state.
        // Use this method to restart any tasks that were paused (or not yet started) when the scene was inactive.
    }

    func sceneWillResignActive(_ scene: UIScene) {
        // Called when the scene will move from an active state to an inactive state.
        // This may occur due to temporary interruptions (ex. an incoming phone call).
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        // Called as the scene transitions from the background to the foreground.
        // Use this method to undo the changes made on entering the background.
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // Called as the scene transitions from the foreground to the background.
        // Use this method to save data, release shared resources, and store enough scene-specific state information
        // to restore the scene back to its current state.
    }


}

