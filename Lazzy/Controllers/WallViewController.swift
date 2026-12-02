import UIKit

/// Le mur de la honte, partagé en direct entre les membres de mes groupes.
/// Le serveur ne renvoie que les preuves encore visibles (durée réglée côté serveur, sans limite pour l'instant).
/// L'écran se met à jour toutes les 10 secondes tant qu'il est affiché.
final class WallViewController: LazzyScreenController {
    private static let refreshInterval: TimeInterval = 10

    private var photoPicker: PhotoPickerCoordinator?
    private var entries: [ShameEntryResponse] = []
    private var myID: Int64?
    private var pendingCount = 0
    private var isLoading = false
    private var refreshTimer: Timer?
    private let refreshControl = UIRefreshControl()

    // Éléments affichés, par identifiant d'entrée, pour les mettre à jour sans tout reconstruire.
    private var photoButtons: [Int64: UIButton] = [:]
    private var tomatoButtons: [Int64: UIButton] = [:]
    /// Nombre de tomates affiché (serveur + mes lancers pas encore confirmés).
    private var tomatoCounts: [Int64: Int64] = [:]
    /// Mes lancers envoyés au serveur mais pas encore confirmés, par entrée.
    private var inFlight: [Int64: Int] = [:]
    /// Entrées sur lesquelles j'ai déjà lancé au moins une tomate.
    private var thrownLocally: Set<Int64> = []

    private let statusLabel = LazzyTheme.label("", size: 14, weight: .semibold, color: .white)
    private lazy var statusCard = LazzyTheme.padded(statusLabel, insets: UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16),
                                                   background: UIColor.black.withAlphaComponent(0.55), radius: 16)

    override func viewDidLoad() {
        super.viewDidLoad()
        // Une texture répétée couvre tout l’écran, même au-delà des photos.
        if let image = UIImage(named: "StoneWall") {
            let size = CGSize(width: 360, height: 360 * image.size.height / image.size.width)
            let tile = UIGraphicsImageRenderer(size: size).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            view.backgroundColor = UIColor(patternImage: tile)
        }
        scrollView.backgroundColor = .clear
        scrollView.contentInset.bottom = 96
        scrollView.verticalScrollIndicatorInsets.bottom = 96
        refreshControl.tintColor = .white
        refreshControl.addTarget(self, action: #selector(load), for: .valueChanged)
        scrollView.refreshControl = refreshControl
        statusCard.isHidden = true

        let add = UIButton(type: .system)
        add.setImage(UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)), for: .normal)
        add.tintColor = .white
        add.backgroundColor = LazzyTheme.orange
        add.layer.cornerRadius = 32
        add.layer.shadowColor = UIColor.black.cgColor
        add.layer.shadowOpacity = 0.22
        add.layer.shadowRadius = 10
        add.layer.shadowOffset = CGSize(width: 0, height: 4)
        add.accessibilityLabel = "Envoyer la preuve de mon gage"
        add.accessibilityIdentifier = "wall.addPhoto"
        add.addAction(UIAction { [weak self] _ in self?.chooseProof() }, for: .touchUpInside)
        add.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(add)
        NSLayoutConstraint.activate([
            add.widthAnchor.constraint(equalToConstant: 64),
            add.heightAnchor.constraint(equalToConstant: 64),
            add.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            add.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -18)
        ])
        rebuildBoard()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        load()
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.load() }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    // MARK: Chargement en direct

    @objc private func load() {
        guard !isLoading else { refreshControl.endRefreshing(); return }
        isLoading = true
        Task {
            defer {
                isLoading = false
                refreshControl.endRefreshing()
            }
            do {
                if myID == nil { myID = try await APIClient.shared.me().id }
                async let wall = APIClient.shared.shameWall()
                async let pending = APIClient.shared.myPendingGages()
                let (fresh, myPending) = try await (wall, pending)
                pendingCount = myPending.count
                apply(fresh)
                updateStatus(error: nil)
            } catch {
                updateStatus(error: error.localizedDescription)
            }
        }
    }

    private func apply(_ fresh: [ShameEntryResponse]) {
        let sameBoard = fresh.map(\.id) == entries.map(\.id) && fresh.map(\.proofUrl) == entries.map(\.proofUrl)
        // Tomates lancées par les autres depuis la dernière actualisation : elles volent aussi sur mon écran.
        var received: [(id: Int64, count: Int64)] = []
        for entry in fresh {
            let server = entry.tomatoes ?? 0
            if let shown = tomatoCounts[entry.id], server > shown, inFlight[entry.id, default: 0] == 0 {
                received.append((entry.id, server - shown))
            }
        }
        entries = fresh
        for entry in fresh {
            let server = entry.tomatoes ?? 0
            // Tant que mes lancers ne sont pas confirmés, on garde le compteur local s'il est plus haut.
            tomatoCounts[entry.id] = inFlight[entry.id, default: 0] > 0 ? max(server, tomatoCounts[entry.id] ?? 0) : server
        }
        if sameBoard { refreshTomatoButtons() } else { rebuildBoard() }
        for (id, count) in received {
            guard let photo = photoButtons[id] else { continue }
            // Au plus 5 tomates animées à la suite, pour ne pas inonder l'écran.
            for index in 0..<Int(min(count, 5)) {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.35) { [weak self, weak photo] in
                    guard let self, let photo else { return }
                    self.throwAnimation(to: photo, from: nil)
                }
            }
        }
    }

    private func updateStatus(error: String?) {
        if let error {
            statusLabel.text = entries.isEmpty ? "\(error)\nTire vers le bas pour réessayer." : nil
        } else if pendingCount > 0 {
            statusLabel.text = "Tu as \(pendingCount) gage\(pendingCount > 1 ? "s" : "") à relever : touche + pour envoyer ta preuve."
        } else {
            statusLabel.text = nil
        }
        statusCard.isHidden = statusLabel.text == nil
    }

    // MARK: Affichage

    private func rebuildBoard() {
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        photoButtons = [:]
        tomatoButtons = [:]
        contentStack.addArrangedSubview(statusCard)
        guard !entries.isEmpty else {
            let empty = LazzyTheme.label("Le mur est vide… pour l’instant.\nQuand quelqu’un rate son objectif, la preuve de son gage s’affiche ici.",
                                         size: 15, weight: .semibold, color: .white)
            empty.textAlignment = .center
            contentStack.addArrangedSubview(LazzyTheme.padded(empty, background: UIColor.black.withAlphaComponent(0.45), radius: 20))
            return
        }
        let left = LazzyTheme.stack([], spacing: 28)
        let offset = UIView(); offset.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let right = LazzyTheme.stack([offset], spacing: 28)
        for (index, entry) in entries.enumerated() {
            let card = photoCard(entry)
            card.transform = CGAffineTransform(rotationAngle: index.isMultiple(of: 2) ? -0.035 : 0.04)
            (index.isMultiple(of: 2) ? left : right).addArrangedSubview(card)
        }
        let columns = LazzyTheme.stack([left, right], axis: .horizontal, spacing: 14)
        columns.distribution = .fillEqually; columns.alignment = .top
        contentStack.addArrangedSubview(columns)
    }

    private func photoCard(_ entry: ShameEntryResponse) -> UIView {
        let photo = UIButton(type: .custom)
        photo.backgroundColor = LazzyTheme.line
        photo.imageView?.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.heightAnchor.constraint(equalTo: photo.widthAnchor, multiplier: 1.25).isActive = true
        photo.accessibilityLabel = "Voir la preuve de \(entry.user.username) : \(entry.gage ?? "gage")"
        photo.addAction(UIAction { [weak self, weak photo] _ in
            let detail = ProofDetailViewController(entry: entry, image: photo?.image(for: .normal))
            self?.present(UINavigationController(rootViewController: detail), animated: true)
        }, for: .touchUpInside)
        photoButtons[entry.id] = photo
        Task { [weak photo] in
            if let image = await APIClient.shared.image(at: entry.proofUrl) { photo?.setImage(image, for: .normal) }
        }

        let name = LazzyTheme.label(entry.user.username, size: 12, weight: .bold)
        name.numberOfLines = 1
        let tomato = UIButton(configuration: .plain())
        tomatoButtons[entry.id] = tomato
        configureTomato(tomato, for: entry)
        tomato.addAction(UIAction { [weak self, weak tomato, weak photo] _ in
            guard let self, let tomato, let photo else { return }
            self.throwTomato(entry.id, button: tomato, photo: photo)
        }, for: .touchUpInside)

        let footer = LazzyTheme.row(name, tomato)
        let stack = LazzyTheme.stack([photo, footer], spacing: 4)
        let card = LazzyTheme.padded(stack, insets: UIEdgeInsets(top: 6, left: 6, bottom: 6, right: 6), radius: 3)
        card.layer.shadowColor = UIColor.black.cgColor; card.layer.shadowOpacity = 0.18
        card.layer.shadowOffset = CGSize(width: 0, height: 5); card.layer.shadowRadius = 6
        let tape = UIView(); tape.backgroundColor = UIColor(hex: 0xEBDFC5).withAlphaComponent(0.88)
        tape.translatesAutoresizingMaskIntoConstraints = false; tape.isUserInteractionEnabled = false
        card.addSubview(tape)
        NSLayoutConstraint.activate([tape.widthAnchor.constraint(equalToConstant: 44), tape.heightAnchor.constraint(equalToConstant: 16), tape.centerXAnchor.constraint(equalTo: card.centerXAnchor), tape.topAnchor.constraint(equalTo: card.topAnchor, constant: -7)])
        return card
    }

    private func configureTomato(_ button: UIButton, for entry: ShameEntryResponse) {
        let count = tomatoCounts[entry.id] ?? entry.tomatoes ?? 0
        let threw = entry.iThrew == true || thrownLocally.contains(entry.id)
        var config = UIButton.Configuration.plain()
        config.title = "🍅 \(count)"
        config.baseForegroundColor = threw ? LazzyTheme.orange : LazzyTheme.ink
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 2, trailing: 0)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming; out.font = LazzyTheme.font(13, .semibold); return out
        }
        button.configuration = config
        button.accessibilityLabel = "Lancer une tomate à \(entry.user.username), \(count) tomates"
    }

    private func refreshTomatoButtons() {
        for entry in entries {
            if let button = tomatoButtons[entry.id] { configureTomato(button, for: entry) }
        }
    }

    // MARK: Tomates

    private func throwTomato(_ id: Int64, button: UIButton, photo: UIView) {
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        if entry.user.id == myID { message("Pas sur toi-même", "Tu ne peux pas te lancer une tomate 🍅"); return }
        // Tomates illimitées : chaque toucher lance une tomate. L'animation part tout de suite,
        // le serveur confirme ensuite et renvoie le nouveau total.
        thrownLocally.insert(id)
        inFlight[id, default: 0] += 1
        tomatoCounts[id] = (tomatoCounts[id] ?? entry.tomatoes ?? 0) + 1
        configureTomato(button, for: entry)
        throwAnimation(to: photo, from: button)
        Task {
            do {
                let response = try await APIClient.shared.throwTomato(at: id)
                if let total = response.tomatoes { tomatoCounts[id] = max(total, tomatoCounts[id] ?? 0) }
            } catch {
                tomatoCounts[id] = max(0, (tomatoCounts[id] ?? 1) - 1)
                message("Tomate perdue", error.localizedDescription)
            }
            inFlight[id, default: 1] -= 1
            if inFlight[id] == 0 { inFlight[id] = nil }
            if let current = entries.first(where: { $0.id == id }), let button = tomatoButtons[id] {
                configureTomato(button, for: current)
            }
        }
    }

    /// Une tomate vole en cloche jusqu'à la photo, en tournant, puis s'écrase.
    /// Sans `source`, elle arrive du bas de l'écran (tomate lancée par quelqu'un d'autre).
    private func throwAnimation(to target: UIView, from source: UIView?) {
        guard target.window != nil else { return }
        let end = target.convert(CGPoint(x: target.bounds.midX, y: target.bounds.midY), to: view)
        guard !UIAccessibility.isReduceMotionEnabled else { splat(at: end, on: target); return }
        let start = source.map { $0.convert(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: view) }
            ?? CGPoint(x: CGFloat.random(in: view.bounds.width * 0.2...view.bounds.width * 0.8), y: view.bounds.maxY + 40)

        let tomato = UILabel()
        tomato.text = "🍅"
        tomato.font = .systemFont(ofSize: 44)
        tomato.sizeToFit()
        tomato.center = end
        view.addSubview(tomato)

        let path = UIBezierPath()
        path.move(to: start)
        path.addQuadCurve(to: end, controlPoint: CGPoint(x: (start.x + end.x) / 2, y: min(start.y, end.y) - 180))
        let flight = CAKeyframeAnimation(keyPath: "position")
        flight.path = path.cgPath
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = CGFloat.pi * 4
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.5
        grow.toValue = 1.4
        let throwGroup = CAAnimationGroup()
        throwGroup.animations = [flight, spin, grow]
        throwGroup.duration = 0.6
        throwGroup.timingFunction = CAMediaTimingFunction(name: .easeIn)

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            tomato.removeFromSuperview()
            self?.splat(at: end, on: target)
        }
        tomato.layer.add(throwGroup, forKey: "throw")
        CATransaction.commit()
    }

    /// Impact : tache rouge, éclaboussures, vibration et carte qui tremble.
    private func splat(at point: CGPoint, on target: UIView) {
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        let red = UIColor(red: 0.84, green: 0.12, blue: 0.08, alpha: 0.88)
        let blob = UIView(frame: CGRect(x: 0, y: 0, width: 90, height: 90))
        blob.center = point
        blob.backgroundColor = red
        blob.layer.cornerRadius = 45
        blob.isUserInteractionEnabled = false
        blob.transform = CGAffineTransform(scaleX: 0.2, y: 0.2)
        view.addSubview(blob)

        var drops: [UIView] = []
        for _ in 0..<10 {
            let size = CGFloat.random(in: 8...16)
            let drop = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
            drop.center = point
            drop.backgroundColor = red
            drop.layer.cornerRadius = size / 2
            drop.isUserInteractionEnabled = false
            view.addSubview(drop)
            drops.append(drop)
        }

        UIView.animate(withDuration: 0.18) {
            blob.transform = CGAffineTransform(scaleX: 1.15, y: 0.9)
        }
        UIView.animate(withDuration: 0.5, delay: 0, options: .curveEaseOut) {
            for (index, drop) in drops.enumerated() {
                let angle = CGFloat(index) / CGFloat(drops.count) * 2 * .pi + CGFloat.random(in: -0.3...0.3)
                let distance = CGFloat.random(in: 50...95)
                drop.center = CGPoint(x: point.x + cos(angle) * distance, y: point.y + sin(angle) * distance)
            }
        }
        UIView.animate(withDuration: 0.6, delay: 0.5, options: []) {
            blob.alpha = 0
            drops.forEach { $0.alpha = 0 }
        } completion: { _ in
            blob.removeFromSuperview()
            drops.forEach { $0.removeFromSuperview() }
        }

        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = [0, -8, 8, -5, 5, 0]
        shake.duration = 0.35
        (target.superview?.superview ?? target).layer.add(shake, forKey: "shake")
    }

    // MARK: Envoi d'une preuve

    private func chooseProof() {
        Task {
            do {
                let pending = try await APIClient.shared.myPendingGages()
                pendingCount = pending.count
                updateStatus(error: nil)
                if pending.isEmpty {
                    message("Aucun gage à relever", "Tu as atteint tes objectifs : rien à prouver. Bravo !")
                } else if pending.count == 1 {
                    confirmProof(for: pending[0])
                } else {
                    askWhichGage(pending)
                }
            } catch {
                message("Gages indisponibles", error.localizedDescription)
            }
        }
    }

    private func askWhichGage(_ pending: [ShameEntryResponse]) {
        let alert = UIAlertController(title: "Quel gage prouves-tu ?", message: nil, preferredStyle: .alert)
        for entry in pending.prefix(6) {
            alert.addAction(UIAlertAction(title: "\(entry.gage ?? "Gage") · \(entry.dayText)", style: .default) { [weak self] _ in
                self?.confirmProof(for: entry)
            })
        }
        alert.addAction(UIAlertAction(title: "Annuler", style: .cancel))
        present(alert, animated: true)
    }

    private func confirmProof(for entry: ShameEntryResponse) {
        let detail = "« \(entry.gage ?? "Ton gage") »\n\nObjectif manqué le \(entry.dayText) dans « \(entry.groupName ?? "ton groupe") » : \((entry.steps ?? 0).stepsText) / \((entry.goal ?? 0).stepsText) pas.\n\nTa photo sera visible par les membres du groupe."
        let alert = UIAlertController(title: "Ton gage, ta preuve", message: detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Annuler", style: .cancel))
        alert.addAction(UIAlertAction(title: "Choisir la photo", style: .default) { [weak self] _ in
            guard let self else { return }
            self.photoPicker = PhotoPickerCoordinator(owner: self) { [weak self] image in self?.upload(image, for: entry) }
            self.photoPicker?.present()
        })
        present(alert, animated: true)
    }

    private func upload(_ image: UIImage, for entry: ShameEntryResponse) {
        statusLabel.text = "Envoi de ta preuve…"
        statusCard.isHidden = false
        Task {
            do {
                try await APIClient.shared.uploadProof(shameID: entry.id, image: image)
                load()
            } catch {
                updateStatus(error: nil)
                message("Preuve non envoyée", error.localizedDescription)
            }
        }
    }
}

/// Détail d'une preuve : photo, gage, jour manqué, temps restant avant disparition.
final class ProofDetailViewController: UIViewController {
    private let entry: ShameEntryResponse
    private let image: UIImage?

    init(entry: ShameEntryResponse, image: UIImage?) {
        self.entry = entry
        self.image = image
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("Utiliser init(entry:image:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = LazzyTheme.background
        title = entry.user.username
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let photo = UIImageView(image: image)
        photo.contentMode = .scaleAspectFit
        let caption = LazzyTheme.label(entry.gage ?? "Gage", size: 22, weight: .bold)
        caption.textAlignment = .center
        var details = "Objectif manqué le \(entry.dayText) dans « \(entry.groupName ?? "le groupe") » : \((entry.steps ?? 0).stepsText) / \((entry.goal ?? 0).stepsText) pas · 🍅 \(entry.tomatoes ?? 0)"
        if let expiry = entry.expiryDate {
            let hoursLeft = max(0, Int(ceil(expiry.timeIntervalSinceNow / 3600)))
            details += "\nVisible encore \(hoursLeft) h"
        } else if let sent = entry.proofDate {
            details += "\nEnvoyée le " + sent.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "fr_FR")))
        }
        let note = LazzyTheme.label(details, size: 13, color: LazzyTheme.muted)
        note.textAlignment = .center
        let stack = LazzyTheme.stack([photo, caption, note], spacing: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24)
        ])
        photo.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        caption.setContentHuggingPriority(.required, for: .vertical)
        note.setContentHuggingPriority(.required, for: .vertical)
    }
}
