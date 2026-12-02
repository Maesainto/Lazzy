import UIKit

extension UIViewController {
    func showAlert(_ title: String, _ message: String, completion: (() -> Void)? = nil) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completion?() })
        present(alert, animated: true)
    }
}

/// Classement du jour d'un groupe (GET /groups/{id}).
final class RankingViewController: UITableViewController {
    private let groupID: Int64
    private var detail: GroupDetail?
    private var myID: Int64?
    private var photo: UIImage?
    /// Photos de profil des membres, déjà découpées en rond, par identifiant.
    private var avatars: [Int64: UIImage] = [:]
    private var isAdmin: Bool { detail?.adminId != nil && detail?.adminId == myID }
    private var rows: [LeaderboardRow] {
        (detail?.leaderboard ?? []).sorted {
            let first = $0.stepsToday ?? 0, second = $1.stepsToday ?? 0
            return first == second ? $0.user.username < $1.user.username : first > second
        }
    }

    init(groupID: Int64) { self.groupID = groupID; super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Utiliser init(groupID:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Classement"
        navigationItem.backButtonDisplayMode = .minimal
        view.backgroundColor = LazzyTheme.background
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "rank")
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Groupes", style: .plain, target: self, action: #selector(close))
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain, target: self, action: #selector(editGroup))
        navigationItem.rightBarButtonItem?.accessibilityLabel = "Paramètres du groupe"
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "group.settings"
        let add = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(inviteFriend))
        add.accessibilityLabel = "Inviter un ami"
        add.accessibilityIdentifier = "group.addMember"
        toolbarItems = [UIBarButtonItem(systemItem: .flexibleSpace), add, UIBarButtonItem(systemItem: .flexibleSpace)]
        refreshControl = UIRefreshControl()
        refreshControl?.tintColor = LazzyTheme.green
        refreshControl?.addTarget(self, action: #selector(load), for: .valueChanged)
        NotificationCenter.default.addObserver(self, selector: #selector(load), name: .lazzyGroupsChanged, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(false, animated: animated)
        load()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let header = tableView.tableHeaderView else { return }
        let size = header.systemLayoutSizeFitting(CGSize(width: tableView.bounds.width, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        if abs(header.frame.height - size.height) > 0.5 || header.frame.width != tableView.bounds.width {
            header.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: size.height)
            tableView.tableHeaderView = header
        }
    }

    @objc private func load() {
        guard isViewLoaded else { return }
        Task {
            defer { refreshControl?.endRefreshing() }
            do {
                async let group = APIClient.shared.group(groupID)
                async let me = APIClient.shared.me()
                let (loadedGroup, loadedMe) = try await (group, me)
                detail = loadedGroup
                myID = loadedMe.id
                updateHeader()
                tableView.reloadData()
                photo = await APIClient.shared.image(at: loadedGroup.photoUrl)
                if photo != nil { updateHeader() }
                await loadAvatars()
            } catch APIError.server(let status, _) where status == 403 || status == 404 {
                // On a quitté le groupe, on en a été retiré, ou il a été supprimé.
                showAlert("Groupe indisponible", "Tu ne fais plus partie de ce groupe.") { [weak self] in
                    self?.dismiss(animated: true)
                }
            } catch {
                showAlert("Classement indisponible", error.localizedDescription)
            }
        }
    }

    private func loadAvatars() async {
        var changed = false
        for row in rows where avatars[row.user.id] == nil {
            if let image = await APIClient.shared.image(at: row.user.avatarUrl) {
                avatars[row.user.id] = Self.roundThumbnail(image)
                changed = true
            }
        }
        if changed { tableView.reloadData() }
    }

    /// Vignette ronde de 80 px, recadrée au centre, pour la liste du classement.
    private static func roundThumbnail(_ image: UIImage, side: CGFloat = 80) -> UIImage {
        let size = CGSize(width: side, height: side)
        let scale = max(side / image.size.width, side / image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
            image.draw(in: CGRect(origin: origin, size: drawn))
        }
    }

    private func updateHeader() {
        guard let detail else { return }
        var lines = [LazzyTheme.label(detail.name, size: 23, weight: .bold),
                     LazzyTheme.label("Minimum : \(detail.dailyGoal.stepsText) pas / jour", size: 14, color: LazzyTheme.muted)]
        if isAdmin { lines.append(LazzyTheme.label("Tu es l’admin du groupe", size: 13, weight: .medium, color: LazzyTheme.green)) }
        let labels = LazzyTheme.stack(lines, spacing: 8)
        let row = LazzyTheme.stack([LazzyTheme.avatar(detail.name, image: photo, size: 64), labels], axis: .horizontal, spacing: 16)
        row.alignment = .center
        let header = LazzyTheme.padded(row, background: .clear, radius: 0)
        header.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 120)
        tableView.tableHeaderView = header
        let empty = LazzyTheme.label("Aucun membre", size: 16, color: LazzyTheme.muted)
        empty.textAlignment = .center
        tableView.backgroundView = rows.isEmpty ? empty : nil
    }

    @objc private func close() { dismiss(animated: true) }

    @objc private func editGroup() {
        guard let detail else { return }
        navigationController?.pushViewController(GroupSettingsViewController(group: detail, isAdmin: isAdmin), animated: true)
    }

    @objc private func inviteFriend() {
        let memberIDs = Set(rows.map(\.user.id))
        let picker = InviteFriendPicker(groupID: groupID, excluding: memberIDs)
        present(UINavigationController(rootViewController: picker), animated: true)
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        rows.isEmpty ? nil : "Pas du jour"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "rank", for: indexPath)
        guard let detail else { return cell }
        let member = rows[indexPath.row]
        let isMe = member.user.id == myID
        let steps = member.stepsToday ?? 0
        let reached = member.goalReached ?? (steps >= detail.dailyGoal)
        var content = cell.defaultContentConfiguration()
        content.text = "\(indexPath.row + 1).  \(member.user.username)\(isMe ? " (toi)" : "")\(member.isAdmin == true ? " · admin" : "")"
        content.secondaryText = "\(steps.stepsText) / \(detail.dailyGoal.stepsText) pas" + (reached ? " · objectif atteint ✓" : "")
        content.secondaryTextProperties.color = reached ? LazzyTheme.green : .secondaryLabel
        // Photo de profil du membre (ou silhouette s'il n'en a pas).
        content.image = avatars[member.user.id] ?? UIImage(systemName: "person.crop.circle.fill")
        content.imageProperties.tintColor = LazzyTheme.muted
        content.imageProperties.maximumSize = CGSize(width: 40, height: 40)
        content.imageProperties.reservedLayoutSize = CGSize(width: 40, height: 40)
        cell.contentConfiguration = content
        cell.selectionStyle = .default
        // Seul l'admin peut retirer un membre (et pas lui-même).
        if isAdmin && !isMe {
            let remove = UIButton(type: .system)
            remove.setImage(UIImage(systemName: "person.badge.minus"), for: .normal)
            remove.tintColor = LazzyTheme.orange
            remove.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
            remove.accessibilityLabel = "Retirer \(member.user.username) du groupe"
            remove.addAction(UIAction { [weak self] _ in self?.confirmRemoval(member.user) }, for: .touchUpInside)
            cell.accessoryView = remove
        } else {
            cell.accessoryView = nil
        }
        return cell
    }

    /// Toucher un membre ouvre son profil (photo, bio, trophées).
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let user = rows[indexPath.row].user
        navigationController?.pushViewController(FriendProfileViewController(user: user, canRemove: false), animated: true)
    }

    private func confirmRemoval(_ user: UserSummary) {
        let alert = UIAlertController(title: "Retirer \(user.username) ?", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Annuler", style: .cancel))
        alert.addAction(UIAlertAction(title: "Retirer du groupe", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                do {
                    try await APIClient.shared.removeMember(user.id, from: self.groupID)
                    NotificationCenter.default.post(name: .lazzyGroupsChanged, object: nil)
                } catch {
                    self.showAlert("Action impossible", error.localizedDescription)
                }
            }
        })
        present(alert, animated: true)
    }
}

/// Liste des amis qui ne sont pas encore dans le groupe ; toucher un ami lui envoie une invitation.
private final class InviteFriendPicker: UITableViewController {
    private let groupID: Int64
    private let excluding: Set<Int64>
    private var candidates: [UserSummary] = []

    init(groupID: Int64, excluding: Set<Int64>) {
        self.groupID = groupID
        self.excluding = excluding
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("Utiliser init(groupID:excluding:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Inviter un ami"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "friend")
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        Task {
            do {
                candidates = try await APIClient.shared.friends().filter { !excluding.contains($0.id) }
                setBackground(candidates.isEmpty ? "Aucun ami à inviter. Ajoute d’abord des amis dans l’onglet Amis." : nil)
                tableView.reloadData()
            } catch {
                setBackground(error.localizedDescription)
            }
        }
    }

    private func setBackground(_ text: String?) {
        guard let text else { tableView.backgroundView = nil; return }
        let label = LazzyTheme.label(text, size: 16, color: LazzyTheme.muted)
        label.textAlignment = .center
        tableView.backgroundView = LazzyTheme.padded(label, background: .clear, radius: 0)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { candidates.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "friend", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = candidates[indexPath.row].username
        content.image = UIImage(systemName: "person.crop.circle.badge.plus")
        content.imageProperties.tintColor = LazzyTheme.green
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let friend = candidates[indexPath.row]
        Task {
            do {
                try await APIClient.shared.invite(friend.id, to: groupID)
                showAlert("Invitation envoyée", "\(friend.username) la verra dans son onglet Groupes.") { [weak self] in
                    self?.dismiss(animated: true)
                }
            } catch {
                showAlert("Invitation impossible", error.localizedDescription)
            }
        }
    }
}

/// Paramètres du groupe : photo (sur cet iPhone), objectif (admin), quitter ou supprimer.
private final class GroupSettingsViewController: UIViewController {
    private let group: GroupDetail
    private let isAdmin: Bool
    private let goalField = UITextField()
    private let avatarContainer = UIStackView()
    private var pendingPhoto: UIImage?
    private var photoPicker: PhotoPickerCoordinator?

    init(group: GroupDetail, isAdmin: Bool) {
        self.group = group
        self.isAdmin = isAdmin
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("Utiliser init(group:isAdmin:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Paramètres du groupe"
        view.backgroundColor = LazzyTheme.background
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Enregistrer", style: .prominent, target: self, action: #selector(save))

        goalField.text = String(group.dailyGoal)
        goalField.keyboardType = .numberPad
        goalField.borderStyle = .roundedRect
        goalField.font = LazzyTheme.font(17)
        goalField.accessibilityLabel = "Minimum de pas par jour"
        goalField.accessibilityIdentifier = "group.goal"
        goalField.heightAnchor.constraint(equalToConstant: 48).isActive = true
        goalField.isEnabled = isAdmin
        goalField.textColor = isAdmin ? LazzyTheme.ink : LazzyTheme.muted
        let toolbar = UIToolbar(); toolbar.sizeToFit()
        toolbar.items = [UIBarButtonItem(systemItem: .flexibleSpace), UIBarButtonItem(title: "Terminé", style: .prominent, target: self, action: #selector(closeKeyboard))]
        goalField.inputAccessoryView = toolbar

        avatarContainer.axis = .vertical; avatarContainer.alignment = .center
        updateAvatar(nil)
        Task {
            if pendingPhoto == nil, let current = await APIClient.shared.image(at: group.photoUrl) { updateAvatar(current) }
        }
        let photo = LazzyTheme.button("Modifier la photo", symbol: "camera", filled: false) { [weak self] in
            guard let self else { return }
            self.view.endEditing(true)
            self.photoPicker = PhotoPickerCoordinator(owner: self) { [weak self] image in
                self?.pendingPhoto = image; self?.updateAvatar(image)
            }
            self.photoPicker?.present()
        }
        photo.isHidden = !isAdmin
        let goalHelp = isAdmin
            ? "Entre 1 000 et 50 000 pas."
            : "Seul l’admin du groupe peut modifier le minimum."
        let leave = LazzyTheme.button(isAdmin ? "Supprimer le groupe" : "Quitter le groupe",
                                      symbol: isAdmin ? "trash" : "rectangle.portrait.and.arrow.right", filled: false) { [weak self] in
            self?.confirmLeaveOrDelete()
        }
        leave.configuration?.baseForegroundColor = LazzyTheme.orange

        let stack = LazzyTheme.stack([
            avatarContainer, photo,
            LazzyTheme.label(isAdmin ? "La photo est visible par tous les membres." : "Seul l’admin peut changer la photo et le minimum.",
                             size: 12, color: LazzyTheme.muted),
            LazzyTheme.stack([LazzyTheme.label("Nom du groupe", size: 14, weight: .semibold),
                              LazzyTheme.label(group.name, size: 17)]),
            LazzyTheme.stack([LazzyTheme.label("Minimum de pas par jour", size: 14, weight: .semibold), goalField,
                              LazzyTheme.label(goalHelp, size: 12, color: LazzyTheme.muted)]),
            leave
        ], spacing: 22)
        let scroll = UIScrollView(); scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false; stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll); scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor)
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
    }

    @objc private func closeKeyboard() { view.endEditing(true) }

    private func updateAvatar(_ image: UIImage?) {
        avatarContainer.arrangedSubviews.forEach { $0.removeFromSuperview() }
        avatarContainer.addArrangedSubview(LazzyTheme.avatar(group.name, image: image, size: 96))
    }

    @objc private func save() {
        view.endEditing(true)
        let goal = Int(goalField.text ?? "")
        if isAdmin {
            guard let goal, (1_000...50_000).contains(goal) else {
                showAlert("Objectif invalide", "Le minimum doit être compris entre 1 000 et 50 000 pas."); return
            }
        }
        Task {
            do {
                if let pendingPhoto { try await APIClient.shared.uploadGroupPhoto(groupID: group.id, image: pendingPhoto) }
                if isAdmin, let goal, goal != group.dailyGoal {
                    try await APIClient.shared.updateGoal(groupID: group.id, dailyGoal: goal)
                }
                NotificationCenter.default.post(name: .lazzyGroupsChanged, object: nil)
                navigationController?.popViewController(animated: true)
            } catch {
                showAlert("Modifications non enregistrées", error.localizedDescription)
            }
        }
    }

    private func confirmLeaveOrDelete() {
        let title = isAdmin ? "Supprimer « \(group.name) » ?" : "Quitter « \(group.name) » ?"
        let detail = isAdmin ? "Le groupe et son classement seront supprimés pour tous les membres." : "Tu pourras le rejoindre à nouveau sur invitation."
        let alert = UIAlertController(title: title, message: detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Annuler", style: .cancel))
        alert.addAction(UIAlertAction(title: isAdmin ? "Supprimer" : "Quitter", style: .destructive) { [weak self] _ in
            guard let self else { return }
            Task {
                do {
                    if self.isAdmin { try await APIClient.shared.deleteGroup(self.group.id) }
                    else { try await APIClient.shared.leaveGroup(self.group.id) }
                    self.navigationController?.dismiss(animated: true) {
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
