import UIKit

/// Onglet Groupes / Amis, alimenté par l'API Lazzy.
/// Section 0 : ce qui attend une réponse (invitations de groupe ou demandes d'ami).
/// Section 1 : mes groupes ou mes amis.
final class GroupsViewController: LazzyScreenController, UITableViewDataSource, UITableViewDelegate {
    private struct FriendRow {
        let user: UserSummary
        var stepsToday: Int?
    }

    private let segmentedControl = UISegmentedControl(items: ["Groupes", "Amis"])
    private let tableView = ContentTableView(frame: .zero, style: .plain)
    private let sectionTitle = LazzyTheme.label("Mes groupes", size: 21, weight: .bold)
    private let statusLabel = LazzyTheme.label("", size: 14, color: LazzyTheme.muted)
    private let refreshControl = UIRefreshControl()
    private var actionButton: UIButton!
    private var showingFriends: Bool { segmentedControl.selectedSegmentIndex == 1 }

    private var groups: [GroupSummary] = []
    private var invitations: [InvitationResponse] = []
    private var friends: [FriendRow] = []
    private var requests: [UserSummary] = []
    private var isLoading = false
    private var loadError: String?
    /// Photos téléchargées (avatars des amis, photos des groupes), rangées par adresse.
    private var images: [String: UIImage] = [:]
    private func image(_ url: String?) -> UIImage? { url.flatMap { images[$0] } }

    override func viewDidLoad() {
        super.viewDidLoad()
        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.selectedSegmentTintColor = LazzyTheme.green
        segmentedControl.backgroundColor = LazzyTheme.line
        segmentedControl.setTitleTextAttributes([.foregroundColor: LazzyTheme.ink, .font: LazzyTheme.font(14, .semibold)], for: .normal)
        segmentedControl.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
        segmentedControl.heightAnchor.constraint(equalToConstant: 46).isActive = true
        segmentedControl.addTarget(self, action: #selector(changeSegment), for: .valueChanged)
        segmentedControl.accessibilityIdentifier = "groups.segment"
        contentStack.addArrangedSubview(segmentedControl)
        contentStack.addArrangedSubview(sectionTitle)
        statusLabel.isHidden = true
        contentStack.addArrangedSubview(statusLabel)
        tableView.dataSource = self; tableView.delegate = self
        tableView.isScrollEnabled = false
        tableView.separatorStyle = .none
        tableView.backgroundColor = .clear
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 130
        tableView.register(SocialCell.self, forCellReuseIdentifier: "social")
        contentStack.addArrangedSubview(tableView)
        actionButton = LazzyTheme.button("Créer un groupe", symbol: "plus") { [weak self] in self?.addItem() }
        contentStack.addArrangedSubview(actionButton)
        refreshControl.tintColor = LazzyTheme.green
        refreshControl.addTarget(self, action: #selector(reload), for: .valueChanged)
        scrollView.refreshControl = refreshControl
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .lazzyGroupsChanged, object: nil)
        updateTexts()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }

    @objc private func changeSegment() {
        updateTexts()
        tableView.reloadData()
    }

    // MARK: Chargement

    @objc private func reload() {
        guard isViewLoaded, !isLoading else { refreshControl.endRefreshing(); return }
        isLoading = true
        Task {
            defer {
                isLoading = false
                refreshControl.endRefreshing()
            }
            do {
                async let groupList = APIClient.shared.groups()
                async let invitationList = APIClient.shared.groupInvitations()
                async let friendList = APIClient.shared.friends()
                async let requestList = APIClient.shared.friendRequests()
                let (loadedGroups, loadedInvitations, loadedFriends, loadedRequests) =
                    try await (groupList, invitationList, friendList, requestList)
                groups = loadedGroups
                invitations = loadedInvitations
                requests = loadedRequests
                friends = loadedFriends.map { FriendRow(user: $0, stepsToday: nil) }
                loadError = nil
                updateTexts()
                tableView.reloadData()
                await loadFriendSteps()
                await loadImages()
            } catch {
                loadError = error.localizedDescription
                updateTexts()
            }
        }
    }

    /// Les pas du jour de chaque ami viennent de son profil (GET /users/{id}).
    private func loadFriendSteps() async {
        var rows = friends
        for index in rows.indices {
            if let profile = try? await APIClient.shared.profile(userID: rows[index].user.id) {
                rows[index].stepsToday = profile.stepsToday
            }
        }
        // La liste a pu être rechargée entre-temps : on ne met à jour que si elle est identique.
        guard rows.map(\.user.id) == friends.map(\.user.id) else { return }
        friends = rows
        tableView.reloadData()
    }

    private func loadImages() async {
        let urls = Set(groups.compactMap(\.photoUrl) + friends.compactMap(\.user.avatarUrl) + requests.compactMap(\.avatarUrl))
        var changed = false
        for url in urls where images[url] == nil {
            if let photo = await APIClient.shared.image(at: url) { images[url] = photo; changed = true }
        }
        if changed { tableView.reloadData() }
    }

    private func updateTexts() {
        sectionTitle.text = showingFriends ? "Mes amis · \(friends.count)" : "Mes groupes · \(groups.count)"
        actionButton.configuration?.title = showingFriends ? "Ajouter un ami" : "Créer un groupe"
        let empty = showingFriends ? (friends.isEmpty && requests.isEmpty) : (groups.isEmpty && invitations.isEmpty)
        if let loadError {
            statusLabel.text = loadError + "\nTire vers le bas pour réessayer."
            statusLabel.textColor = LazzyTheme.orange
        } else if empty && !isLoading {
            statusLabel.text = showingFriends
                ? "Pas encore d’ami. Ajoute quelqu’un avec son pseudo : il recevra une demande."
                : "Pas encore de groupe. Crée le premier, puis invite tes amis."
            statusLabel.textColor = LazzyTheme.muted
        } else {
            statusLabel.text = nil
        }
        statusLabel.isHidden = statusLabel.text == nil
    }

    // MARK: Tableau

    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return showingFriends ? requests.count : invitations.count }
        return showingFriends ? friends.count : groups.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "social", for: indexPath) as! SocialCell
        switch (indexPath.section, showingFriends) {
        case (0, true):
            let user = requests[indexPath.row]
            cell.configure(icon: LazzyTheme.avatar(user.username, color: LazzyTheme.peach, image: image(user.avatarUrl)),
                           title: user.username, detail: "Veut devenir ton ami",
                           footer: "Touche pour répondre", compact: false)
        case (0, false):
            let invitation = invitations[indexPath.row]
            cell.configure(icon: LazzyTheme.avatar(invitation.groupName, color: LazzyTheme.peach, size: 52),
                           title: invitation.groupName,
                           detail: "Invitation de \(invitation.admin?.username ?? "l’admin") · \(invitation.dailyGoal.stepsText) pas / jour",
                           footer: "Touche pour répondre", compact: false)
        case (_, true):
            let friend = friends[indexPath.row]
            cell.configure(icon: LazzyTheme.avatar(friend.user.username, color: indexPath.row.isMultiple(of: 2) ? LazzyTheme.lime : LazzyTheme.peach,
                                                   image: image(friend.user.avatarUrl)),
                           title: friend.user.username,
                           detail: friend.stepsToday.map { "\($0.stepsText) pas aujourd’hui" } ?? "Pas du jour…",
                           footer: "Voir son profil", compact: true)
        default:
            let group = groups[indexPath.row]
            let members = Int(group.membersCount ?? 0)
            cell.configure(icon: LazzyTheme.avatar(group.name, image: image(group.photoUrl), size: 52),
                           title: group.name,
                           detail: "\(members) membre\(members > 1 ? "s" : "") · \(group.dailyGoal.stepsText) pas / jour",
                           footer: group.isAdmin == true ? "Tu es l’admin · Voir le classement" : "Voir le classement",
                           compact: false)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch (indexPath.section, showingFriends) {
        case (0, true):
            answerFriendRequest(requests[indexPath.row])
        case (0, false):
            answerInvitation(invitations[indexPath.row])
        case (_, true):
            let navigation = UINavigationController(rootViewController: FriendProfileViewController(user: friends[indexPath.row].user))
            navigation.modalPresentationStyle = .fullScreen
            present(navigation, animated: true)
        default:
            let navigation = UINavigationController(rootViewController: RankingViewController(groupID: groups[indexPath.row].id))
            navigation.modalPresentationStyle = .fullScreen
            present(navigation, animated: true)
        }
    }

    // MARK: Actions

    /// Lance une action sur le serveur, affiche l'erreur éventuelle, puis recharge les listes.
    private func perform(success: String? = nil, _ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
                if let success { message("C’est fait", success) }
            } catch {
                message("Action impossible", error.localizedDescription)
            }
            reload()
        }
    }

    private func answerFriendRequest(_ user: UserSummary) {
        let alert = UIAlertController(title: "\(user.username) veut devenir ton ami", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Accepter", style: .default) { [weak self] _ in
            self?.perform { try await APIClient.shared.acceptFriendRequest(from: user.id) }
        })
        alert.addAction(UIAlertAction(title: "Refuser", style: .destructive) { [weak self] _ in
            self?.perform { try await APIClient.shared.declineFriendRequest(from: user.id) }
        })
        alert.addAction(UIAlertAction(title: "Plus tard", style: .cancel))
        present(alert, animated: true)
    }

    private func answerInvitation(_ invitation: InvitationResponse) {
        let alert = UIAlertController(title: "Rejoindre « \(invitation.groupName) » ?",
                                      message: "Minimum : \(invitation.dailyGoal.stepsText) pas par jour.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Rejoindre le groupe", style: .default) { [weak self] _ in
            self?.perform { try await APIClient.shared.acceptInvitation(groupID: invitation.groupId) }
        })
        alert.addAction(UIAlertAction(title: "Refuser", style: .destructive) { [weak self] _ in
            self?.perform { try await APIClient.shared.declineInvitation(groupID: invitation.groupId) }
        })
        alert.addAction(UIAlertAction(title: "Plus tard", style: .cancel))
        present(alert, animated: true)
    }

    private func addItem() {
        if showingFriends { askFriendUsername() } else { askNewGroup() }
    }

    private func askFriendUsername() {
        let alert = UIAlertController(title: "Ajouter un ami", message: "Saisis son pseudo Lazzy. Il recevra une demande à accepter.", preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = "Pseudo de ton ami"
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Annuler", style: .cancel))
        alert.addAction(UIAlertAction(title: "Envoyer", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let username = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !username.isEmpty else { self.message("Pseudo manquant", "Saisis le pseudo de ton ami."); return }
            self.perform(success: "Demande envoyée à \(username). Elle apparaîtra dans son onglet Amis.") {
                try await APIClient.shared.sendFriendRequest(to: username)
            }
        })
        present(alert, animated: true)
    }

    private func askNewGroup() {
        let alert = UIAlertController(title: "Créer un groupe", message: "Tu en seras l’admin.", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "Nom du groupe"; $0.autocapitalizationType = .sentences }
        alert.addTextField { $0.placeholder = "Minimum de pas par jour (ex. 10000)"; $0.keyboardType = .numberPad }
        alert.addAction(UIAlertAction(title: "Annuler", style: .cancel))
        alert.addAction(UIAlertAction(title: "Créer", style: .default) { [weak self, weak alert] _ in
            guard let self, let fields = alert?.textFields, fields.count == 2 else { return }
            let name = (fields[0].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // Mêmes limites que le serveur (GroupCreate).
            guard (2...50).contains(name.count) else {
                self.message("Nom invalide", "Choisis un nom de 2 à 50 caractères."); return
            }
            guard let goal = Int(fields[1].text ?? ""), (1_000...50_000).contains(goal) else {
                self.message("Objectif invalide", "Le minimum doit être compris entre 1 000 et 50 000 pas."); return
            }
            self.perform { _ = try await APIClient.shared.createGroup(name: name, dailyGoal: goal) }
        })
        present(alert, animated: true)
    }
}

final class ContentTableView: UITableView {
    override var contentSize: CGSize { didSet { invalidateIntrinsicContentSize() } }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: contentSize.height) }
}
final class SocialCell: UITableViewCell {
    private var card: UIView?
    func configure(icon: UIView, title: String, detail: String, footer: String, compact: Bool) {
        backgroundColor = .clear; selectionStyle = .none
        card?.removeFromSuperview()
        let words = LazzyTheme.stack([LazzyTheme.label(title, size: 16, weight: .bold), LazzyTheme.label(detail, size: 12, color: LazzyTheme.muted)], spacing: 5)
        let top = LazzyTheme.stack([icon, words, LazzyTheme.icon("chevron.right", color: LazzyTheme.muted, size: 12)], axis: .horizontal, spacing: 12)
        top.alignment = .center
        let stack = LazzyTheme.stack([top, LazzyTheme.label(footer, size: 12, weight: .medium, color: compact ? LazzyTheme.muted : LazzyTheme.green)], spacing: 15)
        let card = LazzyTheme.padded(stack, insets: UIEdgeInsets(top: 18, left: 18, bottom: 18, right: 18))
        contentView.addSubview(card); card.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([card.topAnchor.constraint(equalTo: contentView.topAnchor), card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor), card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor), card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)])
        self.card = card
        accessibilityLabel = "\(title), \(detail), \(footer)"
    }
}
