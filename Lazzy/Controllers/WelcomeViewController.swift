import UIKit

/// Écran d'entrée : créer un compte ou se connecter sur le serveur Lazzy.
/// Le compte en ligne est obligatoire pour accéder aux onglets (voir SceneDelegate).
final class WelcomeViewController: UIViewController {
    private let completion: () -> Void

    init(completion: @escaping () -> Void) {
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Utiliser init(completion:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light
        view.backgroundColor = LazzyTheme.background
        view.tintColor = LazzyTheme.green

        let mark = LazzyTheme.padded(
            LazzyTheme.icon("figure.walk", size: 32),
            insets: UIEdgeInsets(top: 16, left: 20, bottom: 16, right: 20),
            background: LazzyTheme.lime, radius: 22
        )
        let title = LazzyTheme.label("Bienvenue sur Lazzy", size: 34, weight: .bold)
        title.accessibilityTraits.insert(.header)
        let profile = ProfileStore.shared
        let hasSavedProfile = profile.hasSavedProfile
        let introText = hasSavedProfile
            ? "Ton profil « \(profile.name) » est enregistré sur cet iPhone. Crée ton compte en ligne ou connecte-toi pour retrouver tes groupes et tes amis."
            : "Crée ton compte ou connecte-toi pour retrouver tes groupes et tes amis."
        let intro = LazzyTheme.label(introText, size: 16, color: LazzyTheme.muted)
        let header = LazzyTheme.stack([mark, title, intro], spacing: 12)
        header.alignment = .leading
        header.setCustomSpacing(20, after: mark)

        let primary = LazzyTheme.button("Créer un compte") { [weak self] in
            self?.showAccount(.register, username: hasSavedProfile ? profile.name : nil)
        }
        primary.accessibilityIdentifier = "welcome.create"
        let signIn = LazzyTheme.button("Se connecter", filled: false) { [weak self] in
            self?.showAccount(.login, username: nil)
        }
        signIn.accessibilityIdentifier = "welcome.signIn"
        let note = LazzyTheme.label("Le serveur Lazzy n’est joignable que depuis le réseau de l’école ou le VPN.",
                                    size: 12, color: LazzyTheme.muted)

        let content = LazzyTheme.stack([header, LazzyTheme.stack([primary, signIn], spacing: 4), note], spacing: 24)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(content)
        let safeArea = view.safeAreaLayoutGuide
        let fullWidth = content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48)
        fullWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safeArea.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 48),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -32),
            content.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            content.widthAnchor.constraint(lessThanOrEqualToConstant: 400),
            fullWidth
        ])
    }

    /// Ouvre le formulaire en feuille ; on peut la refermer en la faisant glisser vers le bas.
    private func showAccount(_ mode: LoginViewController.Mode, username: String?) {
        let login = LoginViewController(mode: mode, prefilledUsername: username) { [weak self] in
            self?.dismiss(animated: true) { self?.completion() }
        }
        login.sheetPresentationController?.prefersGrabberVisible = true
        present(login, animated: true)
    }
}
