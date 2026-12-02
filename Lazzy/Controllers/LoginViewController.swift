import UIKit

/// Connexion et inscription sur le serveur Lazzy, ouvert depuis WelcomeViewController.
final class LoginViewController: UIViewController {
    enum Mode: Int { case login, register }

    private var mode: Mode
    private let prefilledUsername: String?
    private let onSuccess: () -> Void
    private let scrollView = UIScrollView()
    private let stack = LazzyTheme.stack(spacing: 20)
    private let modeControl = UISegmentedControl(items: ["Se connecter", "Créer un compte"])
    private let usernameField = UITextField()
    private let emailField = UITextField()
    private let passwordField = UITextField()
    private let errorLabel = LazzyTheme.label("", size: 13, weight: .medium, color: LazzyTheme.orange)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var emailRow: UIView!
    private var submitButton: UIButton!

    init(mode: Mode = .login, prefilledUsername: String? = nil, onSuccess: @escaping () -> Void) {
        self.mode = mode
        self.prefilledUsername = prefilledUsername
        self.onSuccess = onSuccess
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Utiliser init(mode:prefilledUsername:onSuccess:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = LazzyTheme.background
        overrideUserInterfaceStyle = .light
        buildLayout()
        buildForm()
        updateMode()
    }

    private func buildLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .interactive
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 40),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -24)
        ])
    }

    private func buildForm() {
        stack.addArrangedSubview(LazzyTheme.stack([
            LazzyTheme.label("MARCHE OU HONTE", size: 11, weight: .bold, color: LazzyTheme.orange),
            LazzyTheme.label("Bienvenue sur Lazzy.", size: 34, weight: .bold),
            LazzyTheme.label("Connecte-toi pour retrouver tes groupes, tes amis et le mur de la honte.", size: 14, color: LazzyTheme.muted)
        ], spacing: 7))

        modeControl.selectedSegmentIndex = mode.rawValue
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        stack.addArrangedSubview(modeControl)

        configure(usernameField, placeholder: "Ton pseudo", content: .username)
        usernameField.text = prefilledUsername
        configure(emailField, placeholder: "adresse@mail.fr", content: .emailAddress)
        emailField.keyboardType = .emailAddress
        configure(passwordField, placeholder: "8 caractères minimum", content: .password)
        passwordField.isSecureTextEntry = true
        emailRow = fieldRow("E-mail", emailField)
        let form = LazzyTheme.stack([fieldRow("Pseudo", usernameField), emailRow, fieldRow("Mot de passe", passwordField)], spacing: 16)
        stack.addArrangedSubview(LazzyTheme.padded(form))

        errorLabel.isHidden = true
        errorLabel.accessibilityIdentifier = "login.error"
        stack.addArrangedSubview(errorLabel)
        submitButton = LazzyTheme.button("Se connecter", symbol: "arrow.right") { [weak self] in self?.submit() }
        submitButton.accessibilityIdentifier = "login.submit"
        stack.addArrangedSubview(submitButton)
        spinner.hidesWhenStopped = true
        spinner.color = LazzyTheme.green
        stack.addArrangedSubview(spinner)
        stack.addArrangedSubview(LazzyTheme.label("Le serveur Lazzy n’est joignable que depuis le réseau de l’école ou le VPN.",
                                                  size: 12, color: LazzyTheme.muted))
    }

    private func configure(_ field: UITextField, placeholder: String, content: UITextContentType) {
        field.placeholder = placeholder
        field.textContentType = content
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.font = LazzyTheme.font(16)
        field.textColor = LazzyTheme.ink
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
    }

    private func fieldRow(_ title: String, _ field: UITextField) -> UIView {
        let line = UIView()
        line.backgroundColor = LazzyTheme.line
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return LazzyTheme.stack([LazzyTheme.label(title, size: 13, weight: .semibold, color: LazzyTheme.muted), field, line], spacing: 4)
    }

    @objc private func modeChanged() {
        mode = Mode(rawValue: modeControl.selectedSegmentIndex) ?? .login
        updateMode()
    }

    private func updateMode() {
        emailRow.isHidden = mode == .login
        passwordField.textContentType = mode == .login ? .password : .newPassword
        submitButton.configuration?.title = mode == .login ? "Se connecter" : "Créer mon compte"
        showError(nil)
    }

    private func showError(_ text: String?) {
        errorLabel.text = text
        errorLabel.isHidden = text == nil
    }

    private func setLoading(_ loading: Bool) {
        submitButton.isEnabled = !loading
        modeControl.isEnabled = !loading
        if loading { spinner.startAnimating() } else { spinner.stopAnimating() }
    }

    /// Mêmes règles que le serveur, pour afficher une erreur claire sans requête inutile.
    private func validationError(username: String, email: String, password: String) -> String? {
        guard mode == .register else {
            return username.isEmpty || password.isEmpty ? "Saisis ton pseudo et ton mot de passe." : nil
        }
        if !(3...30).contains(username.count) || username.range(of: "^[A-Za-z0-9_.]+$", options: .regularExpression) == nil {
            return "Le pseudo doit faire de 3 à 30 caractères : lettres sans accent, chiffres, « _ » ou « . »."
        }
        if !email.contains("@") || !email.contains(".") { return "Saisis une adresse e-mail valide." }
        if !(8...72).contains(password.count) { return "Le mot de passe doit faire de 8 à 72 caractères." }
        return nil
    }

    private func submit() {
        view.endEditing(true)
        let username = (usernameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let email = (emailField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let password = passwordField.text ?? ""
        if let problem = validationError(username: username, email: email, password: password) {
            showError(problem)
            return
        }
        showError(nil)
        setLoading(true)
        let mode = self.mode
        Task {
            do {
                if mode == .register {
                    try await APIClient.shared.register(username: username, email: email, password: password)
                } else {
                    try await APIClient.shared.login(username: username, password: password)
                }
                // Première donnée lue sur le serveur : le pseudo du compte remplace le pseudo local.
                // Le jeton est déjà enregistré : un échec ici ne doit pas bloquer l'entrée dans l'app.
                if let me = try? await APIClient.shared.me() {
                    let profile = ProfileStore.shared
                    profile.save(name: me.username, bio: me.bio ?? profile.bio, goal: profile.dailyGoal)
                    if me.avatarUrl == nil, let avatar = profile.avatar {
                        try? await APIClient.shared.uploadAvatar(avatar)
                    }
                    try? await APIClient.shared.syncMyTrophies()
                }
                setLoading(false)
                onSuccess()
            } catch APIError.server(401, _) where mode == .login {
                setLoading(false)
                showError("Pseudo ou mot de passe incorrect.")
            } catch {
                setLoading(false)
                showError(error.localizedDescription)
            }
        }
    }
}
