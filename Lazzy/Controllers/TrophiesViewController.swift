import UIKit

final class TrophiesViewController: UITableViewController {
    private let metrics: [Trophy.Metric] = [.dailySteps, .totalSteps, .goalDays]
    private var earned: [Trophy] { TrophyStore.shared.earned }
    private var equipped: Trophy? { TrophyStore.shared.equipped }
    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Utiliser init()") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Trophées"
        view.backgroundColor = LazzyTheme.background
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "trophy")
        if navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        }
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .lazzyProfileChanged, object: nil)
        reload()
    }
    @objc private func reload() {
        guard isViewLoaded else { return }
        let name = ProfileStore.shared.displayName
        let label = LazzyTheme.label("\(name)\n\(earned.count) / \(Trophy.all.count) trophées", size: 22, weight: .bold)
        label.textAlignment = .center
        label.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 110)
        tableView.tableHeaderView = label
        tableView.reloadData()
    }
    private func trophies(_ section: Int) -> [Trophy] { Trophy.all.filter { $0.metric == metrics[section] } }
    override func numberOfSections(in tableView: UITableView) -> Int { metrics.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { trophies(section).count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        ["En une journée", "Pas cumulés", "Jours validés"][section]
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let trophy = trophies(indexPath.section)[indexPath.row]
        let unlocked = earned.contains { $0.id == trophy.id }
        let cell = tableView.dequeueReusableCell(withIdentifier: "trophy", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = "\(trophy.badge)  \(trophy.name)"
        content.textProperties.color = unlocked ? LazzyTheme.ink : LazzyTheme.muted
        content.textProperties.numberOfLines = 0
        var detail = trophy.requirement
        if equipped?.id == trophy.id { detail += "\nBadge équipé" }
        else if unlocked { detail += "\nObtenu" }
        else {
            detail += "\n\(min(TrophyStore.shared.value(for: trophy.metric), trophy.target).stepsText) / \(trophy.target.stepsText)"
        }
        content.secondaryText = detail; content.secondaryTextProperties.numberOfLines = 0
        cell.contentConfiguration = content
        let symbol = unlocked ? (equipped?.id == trophy.id ? "checkmark.seal.fill" : "checkmark.circle") : "lock.fill"
        let icon = LazzyTheme.icon(symbol, color: unlocked ? LazzyTheme.green : LazzyTheme.muted, size: 20)
        icon.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
        cell.accessoryView = icon
        cell.selectionStyle = unlocked ? .default : .none
        cell.accessibilityIdentifier = "trophy.\(trophy.id)"
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let trophy = trophies(indexPath.section)[indexPath.row]
        guard earned.contains(where: { $0.id == trophy.id }) else { return }
        let isEquipped = equipped?.id == trophy.id
        let alert = UIAlertController(title: "\(trophy.badge) \(trophy.name)", message: trophy.requirement, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: isEquipped ? "Retirer le badge" : "Équiper le badge", style: .default) { _ in
            TrophyStore.shared.equip(isEquipped ? nil : trophy.id)
            Task { try? await APIClient.shared.syncMyTrophies() }
        })
        alert.addAction(UIAlertAction(title: "Annuler", style: .cancel))
        present(alert, animated: true)
    }
}

/// Profil d'un ami, chargé depuis le serveur (GET /users/{id}).
final class FriendProfileViewController: UIViewController {
    private let user: UserSummary
    private let canRemove: Bool
    private let stack = LazzyTheme.stack(spacing: 24)
    private let statusLabel = LazzyTheme.label("Chargement du profil…", size: 14, color: LazzyTheme.muted)
    private let avatarSlot = LazzyTheme.stack()
    private lazy var nameLabel = LazzyTheme.label(user.username, size: 28, weight: .bold)

    /// `canRemove` : affiche « Retirer de mes amis » (depuis la liste d'amis, pas depuis un classement).
    init(user: UserSummary, canRemove: Bool = true) {
        self.user = user
        self.canRemove = canRemove
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("Utiliser init(user:canRemove:)") }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Profil"
        view.backgroundColor = LazzyTheme.background
        navigationItem.backButtonDisplayMode = .minimal
        // Bouton « OK » seulement quand le profil est ouvert seul ; depuis un classement, on a le bouton retour.
        if navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        }
        avatarSlot.alignment = .center
        avatarSlot.addArrangedSubview(LazzyTheme.avatar(user.username, size: 86))
        nameLabel.textAlignment = .center
        let header = LazzyTheme.stack([avatarSlot, nameLabel], spacing: 14)
        header.alignment = .center
        stack.addArrangedSubview(header)
        stack.addArrangedSubview(statusLabel)
        let scroll = UIScrollView(); scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll); scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24), stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor), stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])
        loadProfile()
    }

    private func loadProfile() {
        Task {
            do {
                let profile = try await APIClient.shared.profile(userID: user.id)
                show(profile)
                if let photo = await APIClient.shared.image(at: profile.avatarUrl ?? user.avatarUrl) {
                    avatarSlot.arrangedSubviews.forEach { $0.removeFromSuperview() }
                    avatarSlot.addArrangedSubview(LazzyTheme.avatar(user.username, image: photo, size: 86))
                }
            } catch {
                statusLabel.text = error.localizedDescription
                statusLabel.textColor = LazzyTheme.orange
            }
        }
    }

    private func show(_ profile: ProfileResponse) {
        statusLabel.removeFromSuperview()
        func stat(_ title: String, _ value: String) -> UIView {
            LazzyTheme.stack([LazzyTheme.label(title, size: 14, weight: .semibold, color: LazzyTheme.muted),
                              LazzyTheme.label(value, size: 22, weight: .bold)], spacing: 4)
        }
        if let badge = Trophy.find(profile.equippedTrophy)?.badge { nameLabel.text = "\(user.username) \(badge)" }
        let bio = (profile.bio ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        stack.addArrangedSubview(LazzyTheme.padded(LazzyTheme.stack([
            LazzyTheme.label("Bio", size: 14, weight: .semibold, color: LazzyTheme.muted),
            LazzyTheme.label(bio.isEmpty ? "Aucune bio" : bio, size: 16)
        ], spacing: 6)))
        stack.addArrangedSubview(LazzyTheme.padded(LazzyTheme.stack([
            stat("Pas aujourd’hui", "\((profile.stepsToday ?? 0).stepsText) pas"),
            stat("Moyenne sur 7 jours", "\(Int(profile.average7Days ?? 0).stepsText) pas"),
            stat("Passages sur le mur de la honte", "\(profile.shameCount ?? 0)"),
            stat("Tomates reçues", "\(profile.tomatoesReceived ?? 0)")
        ], spacing: 16)))
        let earnedIDs = Set(profile.trophies ?? [])
        let trophies = Trophy.all.filter { earnedIDs.contains($0.id) }
        stack.addArrangedSubview(LazzyTheme.label("Trophées obtenus · \(trophies.count) / \(Trophy.all.count)", size: 21, weight: .bold))
        if trophies.isEmpty { stack.addArrangedSubview(LazzyTheme.label("Aucun trophée pour l’instant", color: LazzyTheme.muted)) }
        for trophy in trophies {
            stack.addArrangedSubview(LazzyTheme.padded(LazzyTheme.stack([
                LazzyTheme.label("\(trophy.badge) \(trophy.name)", size: 16, weight: .semibold),
                LazzyTheme.label(trophy.requirement, size: 13, color: LazzyTheme.muted)
            ], spacing: 6)))
        }
        let remove = LazzyTheme.button("Retirer de mes amis", symbol: "person.badge.minus", filled: false) { [weak self] in
            self?.confirmRemoval()
        }
        remove.configuration?.baseForegroundColor = LazzyTheme.orange
        if canRemove { stack.addArrangedSubview(remove) }
    }

    private func confirmRemoval() {
        let alert = UIAlertController(title: "Retirer \(user.username) de tes amis ?", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Annuler", style: .cancel))
        alert.addAction(UIAlertAction(title: "Retirer", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                do {
                    try await APIClient.shared.removeFriend(self.user.id)
                    self.dismiss(animated: true) {
                        NotificationCenter.default.post(name: .lazzyGroupsChanged, object: nil)
                    }
                } catch {
                    self.showAlert("Action impossible", error.localizedDescription)
                }
            }
        })
        present(alert, animated: true)
    }
}
