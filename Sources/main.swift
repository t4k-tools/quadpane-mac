import AppKit
import UniformTypeIdentifiers

/// "1 elemento" oppure "3 elementi": singolare e plurale nei messaggi.
func elementi(_ count: Int) -> String { count == 1 ? "1 elemento" : "\(count) elementi" }

final class FileTable: NSTableView {
    weak var pane: Pane?
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 && event.modifierFlags.intersection([.command, .control, .option]).isEmpty { pane?.previewSelection(); return }
        super.keyDown(with: event)
    }
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { _ = target?.perform(action, with: self) }
        return accepted
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let clicked = row(at: convert(event.locationInWindow, from: nil))
        if clicked >= 0 && !selectedRowIndexes.contains(clicked) { selectRowIndexes(IndexSet(integer: clicked), byExtendingSelection: false) }
        if clicked < 0 { deselectAll(nil) }
        _ = target?.perform(action, with: self)
        return super.menu(for: event)
    }
}

final class FileCollection: NSCollectionView {
    weak var pane: Pane?
    override func becomeFirstResponder() -> Bool { let value = super.becomeFirstResponder(); if value { pane?.activate() }; return value }
    override func mouseDown(with event: NSEvent) { pane?.activate(); super.mouseDown(with: event); if event.clickCount == 2 { pane?.openSelection() } }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 && event.modifierFlags.intersection([.command, .control, .option]).isEmpty { pane?.previewSelection(); return }
        if event.keyCode == 36 { pane?.openSelection(); return }
        super.keyDown(with: event)
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        if let index = indexPathForItem(at: convert(event.locationInWindow, from: nil)) {
            if !selectionIndexPaths.contains(index) { selectionIndexPaths = [index] }
        } else { selectionIndexPaths = [] }
        pane?.activate(); return super.menu(for: event)
    }
}

func button(_ title: String, _ target: AnyObject, _ action: Selector, symbol: String? = nil) -> NSButton {
    let b = NSButton(title: title, target: target, action: action)
    b.bezelStyle = .rounded
    if let symbol { b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title); b.imagePosition = .imageOnly; b.toolTip = title }
    return b
}

final class Pane: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSMenuItemValidation, NSMenuDelegate, NSCollectionViewDataSource, NSCollectionViewDelegate {
    let index: Int
    weak var owner: AppDelegate?
    var tabs: [PaneTab]
    var tabIndex: Int
    var currentTab: PaneTab { tabs[tabIndex] }
    var directory: URL { get { currentTab.directory } set { currentTab.directory = newValue } }
    var history: [URL] { get { currentTab.history } set { currentTab.history = newValue } }
    var future: [URL] { get { currentTab.future } set { currentTab.future = newValue } }
    var entries: [Entry] = []
    var visible: [Entry] = []
    private enum LoadMode { case refresh, restore, navigate, back, forward }
    private var loadID = UUID()
    private var loading = false
    private var displayedTabID: UUID?
    private let tabStrip = NSStackView()
    private let browserScroll = NSScrollView()
    private let collection = FileCollection()
    private let thumbnailLayout = NSCollectionViewFlowLayout()
    private var viewSelector: NSSegmentedControl!
    private let thumbnailSlider = NSSlider(value: 88, minValue: 56, maxValue: 144, target: nil, action: nil)
    private var watcher: DirectoryWatcher?
    private var searchControl: TransferControl?
    private var searchNote = ""
    private var stopSearchButton: NSButton!
    private var thumbnails: Bool { currentTab.thumbnails }
    private let openWithMenu = NSMenu(title: "Apri con")
    private var openWithRequestID = UUID()
    private struct ApplicationChoice {
        let files: [URL]
        let application: URL
    }
    private struct ApplicationOption {
        let url: URL
        let name: String
        let isDefault: Bool
        let isPreferred: Bool
        let isPreview: Bool
    }
    let table = FileTable()
    let path = NSTextField()
    let search = NSSearchField()
    let status = NSTextField(labelWithString: "")
    let heading = NSTextField(labelWithString: "")
    var selectedIndexes: IndexSet {
        thumbnails ? IndexSet(collection.selectionIndexPaths.map(\.item)) : table.selectedRowIndexes
    }
    var selected: [URL] { selectedIndexes.compactMap { visible.indices.contains($0) ? visible[$0].url : nil } }

    init(index: Int, directory: URL, owner: AppDelegate, session: PaneSession? = nil) {
        self.index = index; self.owner = owner
        tabs = session?.tabs.isEmpty == false ? session!.tabs : [PaneTab(directory: directory)]
        tabIndex = min(max(session?.selectedIndex ?? 0, 0), tabs.count - 1)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = ChromeView()
        let stack = NSStackView()
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -9)
        ])
        heading.font = .systemFont(ofSize: 12, weight: .semibold)
        heading.lineBreakMode = .byTruncatingMiddle
        let titleRow = NSStackView(views: [heading, button("Attiva", self, #selector(activate)), button("Ingrandisci/ripristina pannello", self, #selector(focusPane), symbol: "arrow.up.left.and.arrow.down.right")])
        titleRow.distribution = .fill; titleRow.spacing = 8
        heading.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(titleRow)
        let tabScroll = NSScrollView(); tabScroll.hasHorizontalScroller = true; tabScroll.autohidesScrollers = true; tabScroll.drawsBackground = false
        tabStrip.orientation = .horizontal; tabStrip.spacing = 3; tabStrip.translatesAutoresizingMaskIntoConstraints = false
        tabScroll.documentView = tabStrip
        tabStrip.heightAnchor.constraint(equalTo: tabScroll.contentView.heightAnchor).isActive = true
        stack.addArrangedSubview(tabScroll)
        let navigation = NSStackView(views: [
            button("Indietro", self, #selector(back), symbol: "chevron.left"),
            button("Avanti", self, #selector(forward), symbol: "chevron.right"),
            button("Cartella superiore", self, #selector(up), symbol: "arrow.up"),
            button("Scegli cartella", self, #selector(choose), symbol: "folder"),
            button("Aggiorna", self, #selector(refresh), symbol: "arrow.clockwise"),
            button("Preferiti", self, #selector(showFavorites(_:)), symbol: "star")
        ])
        viewSelector = NSSegmentedControl(images: [NSImage(systemSymbolName: "list.bullet", accessibilityDescription: "Elenco")!, NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "Miniature")!], trackingMode: .selectOne, target: self, action: #selector(changeView))
        viewSelector.toolTip = "Elenco / miniature compatte"; navigation.addArrangedSubview(viewSelector)
        thumbnailSlider.target = self; thumbnailSlider.action = #selector(resizeThumbnails)
        thumbnailSlider.widthAnchor.constraint(equalToConstant: 65).isActive = true
        thumbnailSlider.toolTip = "Dimensione delle miniature"; navigation.addArrangedSubview(thumbnailSlider)
        navigation.spacing = 4; stack.addArrangedSubview(navigation)
        path.font = .systemFont(ofSize: 12); path.target = self; path.action = #selector(goToPath); path.delegate = self
        path.placeholderString = "Percorso della cartella · Invio per aprire"
        stack.addArrangedSubview(path)
        search.placeholderString = "Filtra per nome in questa cartella"; search.delegate = self
        stopSearchButton = button("Torna alla cartella / interrompi ricerca", self, #selector(stopSearch), symbol: "xmark.circle")
        let searchRow = NSStackView(views: [search, button("Cerca nelle sottocartelle…", self, #selector(advancedSearch), symbol: "magnifyingglass"), stopSearchButton]); searchRow.spacing = 4
        stack.addArrangedSubview(searchRow)
        let scroll = browserScroll; scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true
        table.pane = self; collection.pane = self
        table.headerView = NSTableHeaderView(); table.rowHeight = 27; table.usesAlternatingRowBackgroundColors = true
        table.backgroundColor = ThemeColors.fileList
        table.allowsMultipleSelection = true; table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        for (id, title, width) in [("name", "Nome", 240.0), ("kind", "Tipo", 120.0), ("size", "Dimensione", 85.0), ("date", "Modificato", 130.0), ("parent", "Cartella", 220.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id)); column.title = title; column.width = width
            column.minWidth = id == "name" ? 140 : 75
            column.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true)
            table.addTableColumn(column)
            if id == "parent" { column.isHidden = true; column.sortDescriptorPrototype = nil }
        }
        table.dataSource = self; table.delegate = self; table.target = self
        table.action = #selector(activate); table.doubleAction = #selector(openSelection)
        collection.collectionViewLayout = thumbnailLayout; collection.isSelectable = true; collection.allowsMultipleSelection = true
        collection.backgroundColors = [ThemeColors.fileList]; collection.dataSource = self; collection.delegate = self
        collection.register(ThumbnailItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("Thumbnail"))
        thumbnailLayout.minimumInteritemSpacing = 6; thumbnailLayout.minimumLineSpacing = 5
        thumbnailLayout.sectionInset = NSEdgeInsets(top: 5, left: 5, bottom: 5, right: 5)
        for browser in [table as NSView, collection as NSView] { browser.registerForDraggedTypes([.fileURL]) }
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true); table.setDraggingSourceOperationMask(.copy, forLocal: false)
        collection.setDraggingSourceOperationMask([.copy, .move], forLocal: true); collection.setDraggingSourceOperationMask(.copy, forLocal: false)
        let menu = NSMenu()
        for (title, action) in [("Apri", #selector(openSelection)), ("Anteprima rapida", #selector(previewSelection)), ("Immagini della cartella in Pixea", #selector(openFolderImages)), ("Copia path", #selector(copyPath)), ("Mostra nel Finder", #selector(reveal)), ("Rinomina…", #selector(rename)), ("Sposta nel Cestino…", #selector(trash))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item)
        }
        openWithMenu.delegate = self
        let initialChooser = NSMenuItem(title: "Altra applicazione…", action: #selector(chooseApplication(_:)), keyEquivalent: "")
        initialChooser.target = self; openWithMenu.addItem(initialChooser)
        let openWith = NSMenuItem(title: "Apri con", action: #selector(chooseApplication(_:)), keyEquivalent: "")
        openWith.target = self; openWith.submenu = openWithMenu
        menu.insertItem(openWith, at: 1)
        table.menu = menu; collection.menu = menu; scroll.documentView = table
        stack.addArrangedSubview(scroll)
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true
        status.font = .systemFont(ofSize: 11); status.textColor = ThemeColors.secondaryText
        stack.addArrangedSubview(status)
        for child in [titleRow, tabScroll, navigation, path, searchRow, scroll, status] {
            child.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            if child !== scroll {
                child.setContentHuggingPriority(.required, for: .vertical)
                child.setContentCompressionResistancePriority(.required, for: .vertical)
            }
        }
        scroll.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
        scroll.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        // Only the file list grows; controls and the status line keep their height.
        titleRow.heightAnchor.constraint(equalToConstant: 24).isActive = true
        tabScroll.heightAnchor.constraint(equalToConstant: 26).isActive = true
        navigation.heightAnchor.constraint(equalToConstant: 28).isActive = true
        path.heightAnchor.constraint(equalToConstant: 24).isActive = true
        searchRow.heightAnchor.constraint(equalToConstant: 24).isActive = true
        status.heightAnchor.constraint(equalToConstant: 16).isActive = true
        thumbnailSlider.isContinuous = false
        collection.autoresizingMask = [.width]
        rebuildTabs(); restoreTab(activatePane: false)
    }

    @objc func activate() { owner?.active = index; owner?.updateActive() }
    /// Porta il focus sulla lista del pannello: miniature o tabella, secondo la vista della scheda.
    func focusList() { view.window?.makeFirstResponder(thumbnails ? collection : table) }
    func captureTabState() {
        guard displayedTabID == currentTab.id else { return }
        currentTab.filter = search.stringValue; currentTab.selectedPaths = selected.map(\.path)
        currentTab.scrollY = Double(browserScroll.contentView.bounds.origin.y)
    }
    private func rebuildTabs() {
        for child in tabStrip.arrangedSubviews { tabStrip.removeArrangedSubview(child); child.removeFromSuperview() }
        for (i, tab) in tabs.enumerated() {
            let select = button(tab.directory.lastPathComponent.isEmpty ? "/" : tab.directory.lastPathComponent, self, #selector(selectTab(_:)))
            select.tag = i; select.setButtonType(.pushOnPushOff); select.state = i == tabIndex ? .on : .off
            select.toolTip = tab.directory.path; select.cell?.lineBreakMode = .byTruncatingMiddle
            select.widthAnchor.constraint(lessThanOrEqualToConstant: 145).isActive = true
            let close = button("Chiudi scheda", self, #selector(closeTab(_:)), symbol: "xmark"); close.tag = i
            close.isEnabled = tabs.count > 1
            let group = NSStackView(views: [select, close]); group.spacing = 0; tabStrip.addArrangedSubview(group)
        }
        tabStrip.addArrangedSubview(button("Nuova scheda", self, #selector(newTab), symbol: "plus"))
    }
    @objc func newTab() {
        captureTabState(); tabs.append(PaneTab(directory: directory)); tabIndex = tabs.count - 1
        rebuildTabs(); restoreTab(); owner?.savePaths()
    }
    @objc private func selectTab(_ sender: NSButton) {
        guard tabs.indices.contains(sender.tag), sender.tag != tabIndex else { return }
        captureTabState(); tabIndex = sender.tag; rebuildTabs(); restoreTab(); owner?.savePaths()
    }
    @objc private func closeTab(_ sender: NSButton) {
        guard tabs.count > 1, tabs.indices.contains(sender.tag) else { return }
        captureTabState()
        let currentID = currentTab.id; tabs.remove(at: sender.tag)
        tabIndex = tabs.firstIndex(where: { $0.id == currentID }) ?? min(sender.tag, tabs.count - 1)
        rebuildTabs(); restoreTab(); owner?.savePaths()
    }
    func closeCurrentTab() {
        if tabs.count > 1 { let sender = NSButton(); sender.tag = tabIndex; closeTab(sender) }
        else { owner?.window.performClose(nil) }
    }
    private func restoreTab(activatePane: Bool = true) {
        searchControl?.cancel(); searchControl = nil; watcher?.stop(); watcher = nil
        searchNote = ""
        loadID = UUID(); displayedTabID = nil; search.stringValue = currentTab.filter
        entries = []; visible = []; table.reloadData(); collection.reloadData()
        viewSelector.selectedSegment = thumbnails ? 1 : 0; thumbnailSlider.doubleValue = currentTab.thumbnailSize
        updateBrowserMode()
        if let options = currentTab.searchOptions { startSearch(options, restoring: true) }
        else { loadDirectory(directory, mode: .restore) }
        if activatePane { activate() }
    }
    @objc private func focusPane() { activate(); owner?.toggleFocus() }
    @objc private func changeView() {
        let urls = Set(selected); currentTab.thumbnails = viewSelector.selectedSegment == 1
        updateBrowserMode(); applyFilter(preserving: urls); owner?.savePaths()
    }
    @objc private func resizeThumbnails() {
        let selection = Set(selected)
        currentTab.thumbnailSize = thumbnailSlider.doubleValue; updateBrowserMode(); applyFilter(preserving: selection)
    }
    private func updateBrowserMode() {
        thumbnailSlider.isHidden = !thumbnails
        thumbnailLayout.itemSize = NSSize(width: currentTab.thumbnailSize, height: currentTab.thumbnailSize + 38)
        browserScroll.documentView = thumbnails ? collection : table
        browserScroll.hasHorizontalScroller = !thumbnails
        if thumbnails { collection.frame = NSRect(origin: .zero, size: browserScroll.contentView.bounds.size); thumbnailLayout.invalidateLayout() }
        stopSearchButton.isHidden = currentTab.searchOptions == nil
    }
    @objc private func showFavorites(_ sender: NSButton) {
        activate(); let menu = NSMenu()
        let exists = owner?.favoritePaths.contains(directory.path) == true
        let toggle = NSMenuItem(title: exists ? "Rimuovi questa cartella dai preferiti" : "Aggiungi questa cartella ai preferiti", action: #selector(toggleFavorite), keyEquivalent: ""); toggle.target = self
        menu.addItem(toggle); menu.addItem(.separator())
        for path in owner?.favoritePaths ?? [] {
            let url = URL(fileURLWithPath: path)
            let item = NSMenuItem(title: url.lastPathComponent.isEmpty ? "/" : url.lastPathComponent, action: #selector(openFavorite(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = url; item.toolTip = path; menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY), in: sender)
    }
    @objc private func toggleFavorite() {
        guard let owner else { return }
        if owner.favoritePaths.contains(directory.path) { owner.favoritePaths.removeAll { $0 == directory.path } }
        else { owner.favoritePaths.append(directory.path) }
        UserDefaults.standard.set(owner.favoritePaths, forKey: "favoritePaths")
    }
    @objc private func openFavorite(_ sender: NSMenuItem) { if let url = sender.representedObject as? URL { navigate(url) } }
    @objc func previewSelection() { activate(); (owner?.window as? BrowserWindow)?.togglePreview(selected) }
    @objc func openFolderImages() { activate(); owner?.openFolderImages(directory) }
    @objc func advancedSearch() {
        activate()
        if let options = SearchDialog.ask(initial: currentTab.searchOptions ?? SearchOptions()) { startSearch(options) }
    }
    @objc private func stopSearch() {
        searchControl?.cancel(); searchControl = nil; currentTab.searchOptions = nil; searchNote = ""
        loadDirectory(directory, mode: .navigate)
    }
    private func startSearch(_ options: SearchOptions, restoring: Bool = false) {
        searchControl?.cancel(); watcher?.stop(); watcher = nil
        let token = TransferControl(); searchControl = token; currentTab.searchOptions = options
        let id = UUID(); loadID = id; loading = true; stopSearchButton.isHidden = false
        let root = directory, hidden = owner?.showHidden == true
        status.stringValue = "Ricerca nelle sottocartelle… × per interrompere"
        let restorePaths = restoring ? Set(currentTab.selectedPaths.map { URL(fileURLWithPath: $0) }) : Set(selected)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try DirectorySearch.find(in: root, options: options, showHidden: hidden, control: token) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loadID == id else { return }
                self.loading = false; self.searchControl = nil
                switch result {
                case .success(let results):
                    self.entries = results.entries; self.displayedTabID = self.currentTab.id
                    self.searchNote = (results.truncated ? " · limite di 10.000 risultati" : "") + (results.unreadable.isEmpty ? "" : " · alcune cartelle non leggibili")
                    self.table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("parent"))?.isHidden = false
                    self.applyFilter(preserving: restorePaths); self.path.stringValue = root.path
                    if restoring {
                        self.view.layoutSubtreeIfNeeded()
                        self.browserScroll.contentView.scroll(to: NSPoint(x: 0, y: self.currentTab.scrollY))
                        self.browserScroll.reflectScrolledClipView(self.browserScroll.contentView)
                    }
                    self.owner?.savePaths()
                case .failure(let error):
                    self.status.stringValue = "Ricerca non completata"; self.owner?.show(error)
                }
            }
        }
    }
    func refreshAutomatically() {
        guard !loading, currentTab.searchOptions == nil, owner?.busy == false, !view.isHidden else { return }
        loadDirectory(directory, mode: .refresh, automatic: true)
    }
    private func startWatching() {
        guard watcher?.url != directory, currentTab.searchOptions == nil else { return }
        watcher?.stop()
        let watched = directory
        watcher = DirectoryWatcher(url: watched) { [weak self] in
            guard let self, self.directory == watched else { return }; self.refreshAutomatically()
        }
    }
    func navigate(_ url: URL) { activate(); loadDirectory(url.standardizedFileURL, mode: .navigate) }
    @objc func goToPath() { navigate(URL(fileURLWithPath: (path.stringValue as NSString).expandingTildeInPath)) }
    @objc func up() { navigate(directory.deletingLastPathComponent()) }
    @objc func back() {
        guard let url = history.last else { return }
        activate(); loadDirectory(url, mode: .back)
    }
    @objc func forward() {
        guard let url = future.last else { return }
        activate(); loadDirectory(url, mode: .forward)
    }
    @objc func choose() {
        activate()
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.directoryURL = directory; panel.prompt = "Apri cartella"
        if panel.runModal() == .OK, let url = panel.url { navigate(url) }
    }
    @objc func refresh() { reload() }
    /// `quiet`: un errore di lettura (es. volume smontato) resta nella riga di stato, senza finestra di avviso.
    func reload(quiet: Bool = false) {
        if let options = currentTab.searchOptions { startSearch(options) }
        else { loadDirectory(directory, mode: .refresh, quiet: quiet) }
    }
    /// Aggiorna il campo percorso senza cancellare ciò che l'utente sta digitando:
    /// gli aggiornamenti automatici non lo toccano mai, e un aggiornamento sul posto
    /// (stessa cartella) lo salta mentre il campo è in modifica. Le navigazioni
    /// esplicite lo aggiornano sempre, così dopo Invio compare il percorso normalizzato.
    private func showPath(_ text: String, mode: LoadMode, automatic: Bool) {
        if automatic { return }
        if mode == .refresh && path.currentEditor() != nil { return }
        path.stringValue = text
    }
    private func loadDirectory(_ target: URL, mode: LoadMode, automatic: Bool = false, quiet: Bool = false) {
        if mode != .refresh && mode != .restore { searchControl?.cancel(); searchControl = nil; currentTab.searchOptions = nil; searchNote = "" }
        let id = UUID(); loadID = id; loading = true
        showPath(directory.path, mode: mode, automatic: automatic)
        if !automatic { status.stringValue = "Caricamento di \(target.path)…" }
        let hidden = owner?.showHidden == true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try DirectoryContents.read(target, showHidden: hidden) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loadID == id else { return }
                self.loading = false
                switch result {
                case .success(let contents):
                    if mode == .refresh && contents == self.entries { self.updateStatus(); self.startWatching(); return }
                    let selection = mode == .restore ? Set(self.currentTab.selectedPaths.map { URL(fileURLWithPath: $0) }) : mode == .refresh ? Set(self.selected) : []
                    let scrollY = mode == .restore ? self.currentTab.scrollY : mode == .refresh ? Double(self.browserScroll.contentView.bounds.origin.y) : 0
                    switch mode {
                    case .refresh, .restore: break
                    case .navigate:
                        if target != self.directory { self.history.append(self.directory); self.future.removeAll() }
                    case .back:
                        self.history.removeLast(); self.future.append(self.directory)
                    case .forward:
                        self.future.removeLast(); self.history.append(self.directory)
                    }
                    self.directory = target
                    if mode != .refresh && mode != .restore { self.search.stringValue = ""; self.table.deselectAll(nil); self.collection.selectionIndexPaths = [] }
                    self.displayedTabID = self.currentTab.id
                    self.table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("parent"))?.isHidden = true
                    self.entries = contents; self.applyFilter(preserving: selection)
                    self.view.layoutSubtreeIfNeeded()
                    self.browserScroll.contentView.scroll(to: NSPoint(x: 0, y: scrollY)); self.browserScroll.reflectScrolledClipView(self.browserScroll.contentView)
                    self.stopSearchButton.isHidden = true; self.rebuildTabs(); self.startWatching()
                    self.showPath(target.path, mode: mode, automatic: automatic); self.updateStatus()
                    self.owner?.updateActive(); self.owner?.savePaths()
                case .failure(let error):
                    self.showPath(self.directory.path, mode: mode, automatic: automatic)
                    self.status.stringValue = "Impossibile leggere \(target.path) (cartella o volume non disponibile)"
                    self.watcher?.stop(); self.watcher = nil
                    if !automatic && !quiet { self.owner?.show(error) }
                }
            }
        }
    }
    func applyFilter(preserving selection: Set<URL>? = nil) {
        let selectedURLs = selection ?? Set(selected)
        let descriptor = table.sortDescriptors.first
        visible = DirectoryContents.filtered(entries, query: search.stringValue, sortKey: descriptor?.key, ascending: descriptor?.ascending ?? true)
        table.reloadData()
        collection.reloadData()
        let indices = DirectoryContents.selectionIndexes(in: visible, selected: selectedURLs)
        table.selectRowIndexes(indices, byExtendingSelection: false)
        collection.selectionIndexPaths = Set(indices.map { IndexPath(item: $0, section: 0) })
        updateStatus()
    }
    func updateStatus() {
        guard !loading else { return }
        let total = visible.count, chosen = selected.count
        let noun = currentTab.searchOptions == nil ? (total == 1 ? "elemento" : "elementi") : (total == 1 ? "risultato" : "risultati")
        status.stringValue = "\(total) \(noun) · \(chosen) \(chosen == 1 ? "selezionato" : "selezionati")\(searchNote)"
    }
    func controlTextDidBeginEditing(_ obj: Notification) { activate() }
    func controlTextDidChange(_ obj: Notification) {
        activate()
        if (obj.object as? NSSearchField) === search { applyFilter() }
    }
    func numberOfRows(in tableView: NSTableView) -> Int { visible.count }
    func tableViewSelectionDidChange(_ notification: Notification) { updateStatus() }
    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) { applyFilter() }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = visible[row]
        let cell = FileCell()
        cell.toolTip = entry.url.path
        let label = NSTextField(labelWithString: ""); label.font = .systemFont(ofSize: 12)
        cell.textField = label
        label.lineBreakMode = .byTruncatingMiddle; label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        var leading: CGFloat = 5
        if tableColumn?.identifier.rawValue == "name" {
            label.stringValue = entry.url.lastPathComponent
            let icon = NSImageView(); icon.image = NSWorkspace.shared.icon(forFile: entry.url.path)
            icon.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(icon)
            NSLayoutConstraint.activate([icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4), icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor), icon.widthAnchor.constraint(equalToConstant: 18), icon.heightAnchor.constraint(equalToConstant: 18)])
            leading = 28
        } else if tableColumn?.identifier.rawValue == "kind" {
            label.stringValue = entry.kind.isEmpty ? "—" : entry.kind; cell.secondary = true
        } else if tableColumn?.identifier.rawValue == "size" {
            label.stringValue = entry.directory ? "—" : ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file)
            cell.secondary = true
        } else if tableColumn?.identifier.rawValue == "parent" {
            label.stringValue = entry.url.deletingLastPathComponent().path; cell.secondary = true
        } else {
            label.stringValue = entry.modified.map { DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short) } ?? "—"
            cell.secondary = true
        }
        NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: leading), label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4), label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        cell.updateTextColor()
        return cell
    }
    @objc func openSelection() {
        activate()
        if selected.count == 1, let url = selected.first, let item = visible.first(where: { $0.url == url }), item.directory { navigate(url) }
        else { owner?.openFiles(selected) }
    }
    @objc func reveal() { NSWorkspace.shared.activateFileViewerSelecting(selected.isEmpty ? [directory] : selected) }
    private var canOpenWith: Bool {
        !selected.isEmpty && !selectedIndexes.contains(where: { visible.indices.contains($0) && visible[$0].directory })
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === openWithMenu else { return }
        let requestID = UUID(); openWithRequestID = requestID
        let files = canOpenWith ? selected : []
        menu.removeAllItems()
        guard !files.isEmpty else { return }
        let loadingItem = NSMenuItem(title: "Ricerca applicazioni…", action: nil, keyEquivalent: "")
        loadingItem.isEnabled = false; menu.addItem(loadingItem)
        addApplicationChooser(to: menu, files: files)
        // Launch Services queries run off the UI thread, including for network files.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let workspace = NSWorkspace.shared
            let allImages = files.allSatisfy { file in
                let values = try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.contentTypeKey])
                let type = values?.contentType ?? UTType(filenameExtension: file.pathExtension)
                return type?.conforms(to: .image) == true
            }
            var commonApps: Set<URL>?
            var defaults: [URL] = []
            for file in files {
                let apps = Set(workspace.urlsForApplications(toOpen: file).map { $0.standardizedFileURL })
                commonApps = commonApps.map { $0.intersection(apps) } ?? apps
                if let app = workspace.urlForApplication(toOpen: file) { defaults.append(app.standardizedFileURL) }
            }
            // The user's image viewer remains available even if Launch Services omits it from recommendations.
            if allImages {
                let preferredID = "imagetasks.Pixea"
                let preferred = workspace.urlForApplication(withBundleIdentifier: preferredID) ?? [
                    URL(fileURLWithPath: "/Applications/Pixea.app"),
                    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Pixea.app")
                ].first { Bundle(url: $0)?.bundleIdentifier == preferredID }
                if let preferred { commonApps?.insert(preferred.standardizedFileURL) }
            }
            let defaultApp = defaults.count == files.count && Set(defaults).count == 1 ? defaults.first : nil
            let options = (commonApps ?? []).map { url in
                ApplicationOption(url: url,
                    name: (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension,
                    isDefault: url == defaultApp,
                    isPreferred: allImages && Bundle(url: url)?.bundleIdentifier == "imagetasks.Pixea",
                    isPreview: Bundle(url: url)?.bundleIdentifier == "com.apple.Preview")
            }.sorted {
                if $0.isPreferred != $1.isPreferred { return $0.isPreferred }
                if $0.isDefault != $1.isDefault { return $0.isDefault }
                if $0.isPreview != $1.isPreview { return $0.isPreview }
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.url.path < $1.url.path : order == .orderedAscending
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.openWithRequestID == requestID else { return }
                menu.removeAllItems()
                for option in options {
                    let item = NSMenuItem(title: option.name + (option.isDefault ? " (predefinita)" : ""), action: #selector(self.openWithApplication(_:)), keyEquivalent: "")
                    item.target = self; item.representedObject = ApplicationChoice(files: files, application: option.url)
                    item.toolTip = option.url.path
                    let icon = NSWorkspace.shared.icon(forFile: option.url.path).copy() as? NSImage
                    icon?.size = NSSize(width: 16, height: 16); item.image = icon
                    menu.addItem(item)
                }
                if options.isEmpty {
                    let empty = NSMenuItem(title: "Nessuna applicazione comune trovata", action: nil, keyEquivalent: "")
                    empty.isEnabled = false; menu.addItem(empty)
                }
                self.addApplicationChooser(to: menu, files: files)
            }
        }
    }
    private func addApplicationChooser(to menu: NSMenu, files: [URL]) {
        menu.addItem(.separator())
        let other = NSMenuItem(title: "Altra applicazione…", action: #selector(chooseApplication(_:)), keyEquivalent: "")
        other.target = self; other.representedObject = files; menu.addItem(other)
    }
    @objc private func openWithApplication(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? ApplicationChoice else { return }
        activate(); owner?.openFiles(choice.files, with: choice.application)
    }
    @objc private func chooseApplication(_ sender: NSMenuItem) {
        let files = (sender.representedObject as? [URL]) ?? (canOpenWith ? selected : [])
        guard !files.isEmpty else { return }
        activate()
        let panel = NSOpenPanel()
        panel.title = "Scegli l'applicazione con cui aprire i file"
        panel.prompt = "Apri"; panel.message = "Apre i file selezionati senza cambiare l'applicazione predefinita."
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]; panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        if panel.runModal() == .OK, let app = panel.url { owner?.openFiles(files, with: app) }
    }
    @objc func copyPath() {
        activate()
        let urls = selected
        guard !urls.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString(urls.map(\.path).joined(separator: "\n"), forType: .string) {
            owner?.operationStatus.stringValue = urls.count == 1 ? "Percorso copiato negli appunti." : "\(urls.count) percorsi copiati negli appunti."
        } else {
            owner?.show(NSError(domain: "QuadPane", code: 6, userInfo: [NSLocalizedDescriptionKey: "Impossibile copiare il percorso negli appunti."]))
        }
    }
    @objc func rename() {
        activate(); guard owner?.busy == false, selected.count == 1, let source = selected.first else { return }
        if let name = owner?.prompt("Rinomina elemento", initial: source.lastPathComponent) {
            if name == source.lastPathComponent { return }
            owner?.runItems([source], label: "Rinomina") { url, control in
                try control.checkCancellation(); let renamed = try FileOperations.rename(url, name: name)
                return FileOperations.Outcome(undo: try? UndoStep(source: renamed, destination: url))
            }
        }
    }
    @objc func trash() {
        activate(); let urls = selected; guard owner?.busy == false, !urls.isEmpty else { return }
        let alert = NSAlert(); alert.messageText = "Spostare \(elementi(urls.count)) nel Cestino?"
        alert.informativeText = "Potrai recuperarli dal Cestino del Mac."
        alert.addButton(withTitle: "Sposta nel Cestino"); alert.addButton(withTitle: "Annulla")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        owner?.trashItems(urls)
    }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(rename): return owner?.busy == false && selected.count == 1
        case #selector(trash): return owner?.busy == false && !selected.isEmpty
        case #selector(openSelection), #selector(copyPath), #selector(previewSelection): return !selected.isEmpty
        case #selector(chooseApplication(_:)): return (menuItem.representedObject as? [URL]).map { !$0.isEmpty } ?? canOpenWith
        case #selector(openWithApplication(_:)): return menuItem.representedObject is ApplicationChoice
        default: return true
        }
    }
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { visible.count }
    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("Thumbnail"), for: indexPath) as! ThumbnailItem
        item.configure(visible[indexPath.item], size: currentTab.thumbnailSize); return item
    }
    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) { updateStatus() }
    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) { updateStatus() }
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        visible.indices.contains(row) ? visible[row].url as NSURL : nil
    }
    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        visible.indices.contains(indexPath.item) ? visible[indexPath.item].url as NSURL : nil
    }
    private func validateDrop(_ info: NSDraggingInfo) -> NSDragOperation {
        guard owner?.busy == false, currentTab.searchOptions == nil,
              info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return [] }
        owner?.operationStatus.stringValue = "Rilascia in \(directory.path): scegli Copia o Sposta nella conferma."
        return .copy
    }
    private func acceptDrop(_ info: NSDraggingInfo) -> Bool {
        guard owner?.busy == false, currentTab.searchOptions == nil,
              let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        let target = directory
        activate()
        // Defer confirmation until the drag session has ended.
        DispatchQueue.main.async { self.owner?.confirmDrop(urls, to: target) }
        return true
    }
    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        tableView.setDropRow(-1, dropOperation: .on); return validateDrop(info)
    }
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool { acceptDrop(info) }
    func collectionView(_ collectionView: NSCollectionView, validateDrop info: NSDraggingInfo, proposedIndexPath proposedDropIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>, dropOperation proposedDropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        proposedDropOperation.pointee = .before; return validateDrop(info)
    }
    func collectionView(_ collectionView: NSCollectionView, acceptDrop info: NSDraggingInfo, indexPath: IndexPath, dropOperation: NSCollectionView.DropOperation) -> Bool { acceptDrop(info) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    var window: NSWindow!
    var panes: [Pane] = []
    var active = 0
    /// Destinazione scelta dall'utente e ultimo pannello attivo diverso dall'attuale: servono a
    /// non perdere la scelta quando entrando in una cartella si attiva il pannello di destinazione.
    private var preferredDestination = 1
    private var previousActive = 0
    private var trackedActive = 0
    var showHidden = false
    let destination = NSPopUpButton()
    let operationStatus = NSTextField(labelWithString: "Pronto")
    private var currentControl: TransferControl?
    var busy: Bool { currentControl != nil }
    private var mutationControls: [NSControl] = []
    private var cancelButton: NSButton!
    private var progressTimer: Timer?
    private var operationLabel = ""
    private var operationTotal = 0
    private var operationCompleted = 0
    private var exitWhenFinished = false
    private var selectedTheme: AppTheme = .dark
    private var themeSelector: NSSegmentedControl!
    var favoritePaths: [String] = []
    private let workspaceGrid = WorkspaceGrid()
    private var layoutSelector: NSSegmentedControl!
    private var refreshTimer: Timer?
    private var undoJournal: [UndoBatch] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        selectedTheme = UserDefaults.standard.string(forKey: "appearanceTheme").flatMap(AppTheme.init(rawValue:)) ?? (AppTheme.isDark(NSApp.effectiveAppearance) ? .dark : .light)
        NSApp.appearance = selectedTheme.appearance
        if let iconURL = Bundle.main.url(forResource: "QuadPane", withExtension: "icns"), let icon = NSImage(contentsOf: iconURL) { NSApp.applicationIconImage = icon }
        setupMenu()
        let home = FileManager.default.homeDirectoryForCurrentUser
        favoritePaths = UserDefaults.standard.stringArray(forKey: "favoritePaths") ?? [home.path, home.appendingPathComponent("Desktop").path, home.appendingPathComponent("Documents").path, home.appendingPathComponent("Downloads").path]
        let sessions = UserDefaults.standard.data(forKey: "paneSessions.v1").flatMap { try? JSONDecoder().decode([PaneSession].self, from: $0) } ?? []
        let paths = UserDefaults.standard.stringArray(forKey: "panePaths") ?? []
        panes = (0..<4).map { i in
            let url = paths.indices.contains(i) ? URL(fileURLWithPath: paths[i]) : home
            return Pane(index: i, directory: url, owner: self, session: sessions.indices.contains(i) ? sessions[i] : nil)
        }
        window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 840), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.delegate = self
        window.backgroundColor = ThemeColors.chrome; window.titlebarAppearsTransparent = true
        window.title = "QuadPane — cartelle e immagini, una finestra"; window.contentMinSize = NSSize(width: 940, height: 650)
        window.setFrameAutosaveName("QuadPaneWindow")
        // Vero solo se esiste una posizione salvata: in quel caso non va centrata
        let hasSavedFrame = window.setFrameUsingName("QuadPaneWindow")
        let root = ChromeView()
        let toolbar = NSStackView(); toolbar.spacing = 8; toolbar.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        let brand = NSTextField(labelWithString: "QUADPANE"); brand.font = .systemFont(ofSize: 14, weight: .bold)
        toolbar.addArrangedSubview(brand)
        for (title, action) in [("Nuova cartella", #selector(newFolder)), ("Copia →", #selector(copyItems)), ("Sposta →", #selector(moveItems))] {
            let control = button(title, self, action); mutationControls.append(control); toolbar.addArrangedSubview(control)
        }
        destination.addItems(withTitles: ["Pannello 1", "Pannello 2", "Pannello 3", "Pannello 4"]); destination.selectItem(at: 1)
        // Serve per poter disabilitare la voce del pannello attivo: con l'abilitazione automatica verrebbe riabilitata
        destination.autoenablesItems = false
        destination.target = self; destination.action = #selector(destinationChosen)
        toolbar.addArrangedSubview(destination)
        let hidden = NSButton(checkboxWithTitle: "File nascosti", target: self, action: #selector(toggleHidden))
        toolbar.addArrangedSubview(hidden)
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        toolbar.addArrangedSubview(spacer)
        themeSelector = NSSegmentedControl(labels: ["Scuro", "Chiaro"], trackingMode: .selectOne, target: self, action: #selector(changeTheme(_:)))
        themeSelector.selectedSegment = selectedTheme.segment
        themeSelector.toolTip = "Aspetto dell'app: scuro oppure chiaro con interfaccia grigio medio. La scelta viene ricordata."
        themeSelector.setAccessibilityLabel("Aspetto")
        themeSelector.setContentCompressionResistancePriority(.required, for: .horizontal)
        toolbar.addArrangedSubview(themeSelector)
        let help = button("?", self, #selector(showHelp)); help.bezelStyle = .helpButton
        help.toolTip = "Guida al funzionamento di QuadPane"; help.setAccessibilityLabel("Apri la guida di QuadPane")
        toolbar.addArrangedSubview(help)
        let split = workspaceGrid
        let storedLayout = UserDefaults.standard.integer(forKey: "workspaceLayout")
        split.mode = [1, 2, 4].contains(storedLayout) ? storedLayout : 4
        for pane in panes { split.addSubview(pane.view) }
        layoutSelector = NSSegmentedControl(labels: ["1", "2", "4"], trackingMode: .selectOne, target: self, action: #selector(changeLayout))
        layoutSelector.selectedSegment = [1, 2, 4].firstIndex(of: split.mode) ?? 2
        layoutSelector.toolTip = "Numero di pannelli visibili"
        let workspaceBar = NSStackView(views: [NSTextField(labelWithString: "Pannelli"), layoutSelector, button("Ingrandisci attivo", self, #selector(toggleFocus)), button("Immagini → Pixea", self, #selector(openCurrentImages)), button("Cerca sottocartelle…", self, #selector(searchActive))])
        workspaceBar.spacing = 8; workspaceBar.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 3, right: 12)
        operationStatus.font = .systemFont(ofSize: 11); operationStatus.textColor = ThemeColors.secondaryText
        cancelButton = button("Annulla", self, #selector(cancelOperation)); cancelButton.isEnabled = false
        operationStatus.lineBreakMode = .byTruncatingMiddle
        operationStatus.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [operationStatus, cancelButton]); footer.spacing = 8
        footer.edgeInsets = NSEdgeInsets(top: 3, left: 12, bottom: 3, right: 12)
        for item in [toolbar, workspaceBar, split, footer] {
            item.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(item)
        }
        window.contentView = root
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: root.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 44),
            workspaceBar.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            workspaceBar.leadingAnchor.constraint(equalTo: root.leadingAnchor), workspaceBar.trailingAnchor.constraint(equalTo: root.trailingAnchor), workspaceBar.heightAnchor.constraint(equalToConstant: 30),
            split.topAnchor.constraint(equalTo: workspaceBar.bottomAnchor),
            split.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            split.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            split.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 34)
        ])
        if !hasSavedFrame { window.center() }
        window.makeKeyAndOrderFront(nil)
        root.layoutSubtreeIfNeeded()
        updateActive(); NSApp.activate(ignoringOtherApps: true)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.window.isVisible, !self.busy else { return }
            for pane in self.panes { pane.refreshAutomatically() }
        }
        if CommandLine.arguments.contains("--smoke-test") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let healthy = self.window.isVisible && self.panes.count == 4 && self.workspaceGrid.visibleIndices.allSatisfy { self.panes[$0].table.numberOfColumns == 4 && self.panes[$0].view.bounds.height > 100 && self.panes[$0].view.bounds.width > 100 }
                print(healthy ? "SMOKE PASS: finestra e quattro pannelli visibili" : "SMOKE FAIL")
                NSApp.terminate(nil)
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    @objc func showHelp() {
        guard let guide = Bundle.main.url(forResource: "QuadPane-Guida", withExtension: "html") else {
            show(NSError(domain: "QuadPane", code: 24, userInfo: [NSLocalizedDescriptionKey: "La guida non è presente nel pacchetto dell'applicazione."]))
            return
        }
        // Query the default browser's handler locally; the URL itself is never opened.
        let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://localhost")!)
        openFiles([guide], with: browser)
    }
    @objc func changeLayout() {
        workspaceGrid.mode = [1, 2, 4][max(0, layoutSelector.selectedSegment)]; workspaceGrid.focused = false
        UserDefaults.standard.set(workspaceGrid.mode, forKey: "workspaceLayout")
        updateActive()
    }
    @objc func toggleFocus() { workspaceGrid.focused.toggle(); updateActive() }
    /// Rende attivo il pannello scelto dal menu Pannelli (Cmd-1 … Cmd-4).
    @objc func selectPane(_ sender: NSMenuItem) { activatePane(sender.tag) }
    func activatePane(_ index: Int) {
        guard panes.indices.contains(index) else { return }
        active = index; updateActive()
        // Con layout a 1 o 2 pannelli, o con un pannello ingrandito, la vista da mostrare cambia:
        // il layout va applicato prima del focus, altrimenti la lista è ancora nascosta e rifiuta il focus.
        workspaceGrid.layoutSubtreeIfNeeded()
        panes[index].focusList()
    }
    @objc func searchActive() { panes[active].advancedSearch() }
    @objc func openCurrentImages() { openFolderImages(panes[active].directory) }
    @objc func newActiveTab() { panes[active].newTab() }
    @objc func closeActiveTab() { panes[active].closeCurrentTab() }
    @objc func previewActive() { panes[active].previewSelection() }
    func windowDidBecomeKey(_ notification: Notification) { if !busy { panes.forEach { $0.refreshAutomatically() } } }
    @objc func changeTheme(_ sender: NSSegmentedControl) {
        selectedTheme = sender.selectedSegment == 0 ? .dark : .light
        NSApp.appearance = selectedTheme.appearance
        UserDefaults.standard.set(selectedTheme.rawValue, forKey: "appearanceTheme")
        updateActive()
        // Redraw existing rows; changing appearance must preserve selection and navigation.
        for pane in panes { pane.view.needsDisplay = true; pane.table.needsDisplay = true }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { if busy { requestExit(); return false }; return true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if busy { requestExit(); return .terminateCancel }; savePaths(); return .terminateNow
    }
    private func requestExit() {
        guard !exitWhenFinished else { return }
        let alert = NSAlert(); alert.messageText = "È in corso un'operazione sui file."
        alert.informativeText = "Puoi richiedere l'annullamento e uscire al termine della pulizia. Gli elementi già completati rimangono. Se il disco non risponde, sarà necessario attendere il sistema."
        alert.addButton(withTitle: "Continua l'operazione"); alert.addButton(withTitle: "Annulla operazione ed esci")
        if alert.runModal() == .alertSecondButtonReturn { exitWhenFinished = true; cancelOperation() }
    }
    @objc func cancelOperation() {
        currentControl?.cancel(); cancelButton.isEnabled = false
        operationStatus.stringValue = "Annullamento richiesto; attendo il disco e ripulisco i dati temporanei…"
    }
    func setupMenu() {
        let menu = NSMenu(); let app = NSMenuItem(); menu.addItem(app); app.submenu = NSMenu()
        app.submenu?.addItem(withTitle: "Informazioni su QuadPane", action: #selector(about), keyEquivalent: "").target = self
        app.submenu?.addItem(.separator()); app.submenu?.addItem(withTitle: "Esci da QuadPane", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenuItem(); edit.submenu = NSMenu(title: "Modifica"); menu.addItem(edit)
        let undo = edit.submenu!.addItem(withTitle: "Annulla operazione sui file", action: #selector(undoFileOperation), keyEquivalent: "z"); undo.target = self
        for (title, action, key) in [("Taglia testo", #selector(NSText.cut(_:)), "x"), ("Copia testo", #selector(NSText.copy(_:)), "c"), ("Incolla testo", #selector(NSText.paste(_:)), "v"), ("Seleziona tutto", #selector(NSText.selectAll(_:)), "a")] {
            edit.submenu?.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let file = NSMenuItem(); file.submenu = NSMenu(title: "File"); menu.addItem(file)
        for (title, action, key) in [("Apri cartella…", #selector(chooseActive), "o"), ("Nuova cartella…", #selector(newFolder), "n"), ("Nuova scheda", #selector(newActiveTab), "t"), ("Chiudi scheda", #selector(closeActiveTab), "w"), ("Anteprima rapida (Spazio)", #selector(previewActive), ""), ("Immagini della cartella in Pixea", #selector(openCurrentImages), ""), ("Cerca nelle sottocartelle…", #selector(searchActive), "f"), ("Aggiorna pannelli", #selector(reloadAll), "r")] {
            let item = file.submenu!.addItem(withTitle: title, action: action, keyEquivalent: key); item.target = self
        }
        let panesMenu = NSMenuItem(); panesMenu.submenu = NSMenu(title: "Pannelli"); menu.addItem(panesMenu)
        for number in 1...4 {
            let item = panesMenu.submenu!.addItem(withTitle: "Pannello \(number)", action: #selector(selectPane(_:)), keyEquivalent: "\(number)")
            item.target = self; item.tag = number - 1
        }
        let help = NSMenuItem(); help.submenu = NSMenu(title: "Aiuto"); menu.addItem(help)
        let guide = help.submenu!.addItem(withTitle: "Guida di QuadPane", action: #selector(showHelp), keyEquivalent: "?"); guide.target = self
        NSApp.helpMenu = help.submenu
        NSApp.mainMenu = menu
    }
    @objc func about() {
        NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "QuadPane", .applicationVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.3.2", .credits: NSAttributedString(string: "Gestore file nativo per macOS ispirato alla vista a quattro pannelli. Progetto indipendente da Q-Dir e SoftwareOK.")])
    }
    func savePaths() {
        panes.forEach { $0.captureTabState() }
        UserDefaults.standard.set(panes.map { $0.directory.path }, forKey: "panePaths")
        if let data = try? JSONEncoder().encode(panes.map { PaneSession(tabs: $0.tabs, selectedIndex: $0.tabIndex) }) { UserDefaults.standard.set(data, forKey: "paneSessions.v1") }
    }
    /// Aggiorna le voci del selettore di destinazione: nome della cartella, suffisso per i pannelli
    /// non visibili nel layout corrente, voce del pannello attivo disabilitata. Se la destinazione
    /// selezionata coincide con il pannello attivo, passa al primo pannello diverso, preferendo uno visibile.
    func updateDestinationMenu() {
        guard panes.count == destination.numberOfItems else { return }
        let visibleNow = workspaceGrid.visibleIndices
        for (i, pane) in panes.enumerated() {
            var name = pane.directory.lastPathComponent.isEmpty ? "/" : pane.directory.lastPathComponent
            if name.count > 18 { name = String(name.prefix(17)) + "…" }
            destination.item(at: i)?.title = "Pannello \(i + 1) · \(name)" + (visibleNow.contains(i) ? "" : " (nascosto)")
            destination.item(at: i)?.isEnabled = i != active
        }
        // Si torna sempre alla destinazione scelta dall'utente. Se il pannello scelto è quello attivo
        // (ci si è appena cliccato dentro), la destinazione diventa il pannello che era attivo prima,
        // e riprende il posto scelto appena si torna a quel pannello.
        let others = panes.indices.filter { $0 != active }
        var wanted = preferredDestination
        if wanted == active || !panes.indices.contains(wanted) {
            wanted = others.contains(previousActive) ? previousActive : (others.first(where: { visibleNow.contains($0) }) ?? others.first ?? wanted)
        }
        if wanted != active, destination.numberOfItems > wanted { destination.selectItem(at: wanted) }
        // Riseleziona la voce corrente per far aggiornare il titolo mostrato nel pulsante
        if destination.indexOfSelectedItem >= 0 { destination.selectItem(at: destination.indexOfSelectedItem) }
    }
    @objc func destinationChosen() { preferredDestination = destination.indexOfSelectedItem }
    func updateActive() {
        if active != trackedActive { previousActive = trackedActive; trackedActive = active }
        workspaceGrid.activeIndex = active
        updateDestinationMenu()
        for pane in panes {
            pane.heading.stringValue = "\(pane.index == active ? "● " : "")PANNELLO \(pane.index + 1) · \(pane.directory.lastPathComponent)"
            pane.heading.textColor = pane.index == active ? ThemeColors.activeHeading : ThemeColors.secondaryText
        }
    }
    func show(_ error: Error) { let alert = NSAlert(error: error); alert.runModal() }
    func openFiles(_ urls: [URL], with applicationURL: URL? = nil) {
        guard !urls.isEmpty else { return }
        if let applicationURL {
            NSWorkspace.shared.open(urls, withApplicationAt: applicationURL, configuration: NSWorkspace.OpenConfiguration()) { application, error in
                DispatchQueue.main.async {
                    if let error {
                        self.show(NSError(domain: "QuadPane", code: 11, userInfo: [NSLocalizedDescriptionKey: "Impossibile aprire i file con \(applicationURL.lastPathComponent):\n\(error.localizedDescription)\n\n" + urls.map(\.path).joined(separator: "\n")]))
                    } else if application == nil {
                        self.show(NSError(domain: "QuadPane", code: 11, userInfo: [NSLocalizedDescriptionKey: "L'applicazione \(applicationURL.lastPathComponent) non è stata avviata."]))
                    }
                }
            }
            return
        }
        func openNext(_ index: Int, failures: [String]) {
            guard index < urls.count else {
                if !failures.isEmpty { show(NSError(domain: "QuadPane", code: 10, userInfo: [NSLocalizedDescriptionKey: "Impossibile aprire alcuni elementi:\n\n" + failures.joined(separator: "\n")])) }
                return
            }
            let url = urls[index]
            NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { application, error in
                DispatchQueue.main.async {
                    var messages = failures
                    if let error { messages.append("\(url.path): \(error.localizedDescription)") }
                    else if application == nil { messages.append("\(url.path): nessuna applicazione disponibile.") }
                    openNext(index + 1, failures: messages)
                }
            }
        }
        openNext(0, failures: [])
    }
    func openFolderImages(_ directory: URL) {
        operationStatus.stringValue = "Cerco le immagini in \(directory.path)…"
        let hidden = showHidden
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () throws -> ([URL], URL) in
                let images = try DirectoryContents.read(directory, showHidden: hidden).filter { entry in
                    guard !entry.directory else { return false }
                    let type = (try? entry.url.resolvingSymlinksInPath().resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: entry.url.pathExtension)
                    return type?.conforms(to: .image) == true
                }.map(\.url).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                guard !images.isEmpty else { throw NSError(domain: "QuadPane", code: 22, userInfo: [NSLocalizedDescriptionKey: "Nessuna immagine trovata in \(directory.path). La ricerca riguarda soltanto questa cartella."]) }
                let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "imagetasks.Pixea") ?? [URL(fileURLWithPath: "/Applications/Pixea.app"), FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Pixea.app")].first { Bundle(url: $0)?.bundleIdentifier == "imagetasks.Pixea" }
                guard let app else { throw NSError(domain: "QuadPane", code: 23, userInfo: [NSLocalizedDescriptionKey: "Pixea non è disponibile. Puoi usare Apri con per scegliere un'altra applicazione."]) }
                return (images, app)
            }
            DispatchQueue.main.async {
                switch result {
                case .success(let (images, app)):
                    self.operationStatus.stringValue = "Invio \(images.count) immagini a Pixea…"; self.openFiles(images, with: app)
                case .failure(let error): self.show(error)
                }
            }
        }
    }
    func confirmDrop(_ urls: [URL], to target: URL) {
        guard !busy else { operationStatus.stringValue = "Attendi o annulla l'operazione in corso."; return }
        let alert = NSAlert(); alert.messageText = "Trasferire \(elementi(urls.count))?"
        alert.informativeText = "Destinazione: \(target.path)\n\nScegli Copia per conservare gli originali o Sposta per trasferirli. I file già presenti vengono saltati, mai sostituiti."
        alert.addButton(withTitle: "Copia"); alert.addButton(withTitle: "Sposta"); alert.addButton(withTitle: "Annulla")
        let answer = alert.runModal()
        guard answer == .alertFirstButtonReturn || answer == .alertSecondButtonReturn else { return }
        let move = answer == .alertSecondButtonReturn
        runItems(urls, label: move ? "Spostamento" : "Copia", skipConflicts: true) { url, control in try FileOperations.transfer(url, to: target, move: move, control: control) }
    }
    @objc func undoFileOperation() {
        if let text = window.firstResponder as? NSTextView { text.undoManager?.undo(); return }
        guard !busy, let batch = undoJournal.last else { return }
        let alert = NSAlert(); alert.messageText = "Annullare \(batch.label.lowercased())?"
        alert.informativeText = "\(elementi(batch.steps.count)). Rinomine, spostamenti e Cestino vengono ripristinati senza sostituire file esistenti. Copie e cartelle create vengono spostate nel Cestino, comprese eventuali modifiche successive."
        alert.addButton(withTitle: "Annulla operazione sui file"); alert.addButton(withTitle: "Mantieni")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let reverse = Array(batch.steps.reversed())
        runItems(reverse.map(\.source), label: "Ripristino", recordUndo: false, onFinished: { count in
            guard !self.undoJournal.isEmpty else { return }
            if count >= self.undoJournal[self.undoJournal.count - 1].steps.count { self.undoJournal.removeLast() }
            else { self.undoJournal[self.undoJournal.count - 1].steps.removeLast(count) }
        }) { url, control in
            guard let step = reverse.first(where: { $0.source == url }) else { throw CocoaError(.fileNoSuchFile) }
            return try step.perform(control: control)
        }
    }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(newFolder) { return !busy }
        if menuItem.action == #selector(selectPane(_:)) { menuItem.state = menuItem.tag == active ? .on : .off; return true }
        if menuItem.action == #selector(undoFileOperation) {
            if let text = window?.firstResponder as? NSTextView { menuItem.title = "Annulla modifica testo"; return text.undoManager?.canUndo == true }
            menuItem.title = undoJournal.last.map { "Annulla \($0.label.lowercased())" } ?? "Annulla operazione sui file"
            return !busy && !undoJournal.isEmpty
        }
        if menuItem.action == #selector(previewActive) { return panes.indices.contains(active) && !panes[active].selected.isEmpty }
        return true
    }
    func prompt(_ title: String, initial: String) -> String? {
        let alert = NSAlert(); alert.messageText = title
        let field = NSTextField(string: initial); field.frame = NSRect(x: 0, y: 0, width: 340, height: 24)
        alert.accessoryView = field; alert.addButton(withTitle: "Conferma"); alert.addButton(withTitle: "Annulla")
        alert.window.initialFirstResponder = field
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }
    @objc func chooseActive() { panes[active].choose() }
    /// Dopo ogni operazione i pannelli si ricaricano in silenzio: un pannello su una cartella sparita non deve interrompere il lavoro negli altri.
    @objc func reloadAll() { panes.forEach { $0.reload(quiet: true) }; updateActive() }
    @objc func toggleHidden(_ sender: NSButton) { showHidden = sender.state == .on; reloadAll() }
    func trashItems(_ urls: [URL]) {
        runItems(urls, label: "Cestino") { url, _ in
            var result: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &result)
            return FileOperations.Outcome(undo: result.flatMap { try? UndoStep(source: $0 as URL, destination: url) })
        }
    }
    @objc func newFolder() {
        guard !busy else { return }
        let directory = panes[active].directory
        guard let name = prompt("Nuova cartella nel pannello \(active + 1)", initial: "Nuova cartella") else { return }
        runItems([directory], label: "Creazione cartella") { directory, control in
            try control.checkCancellation()
            let url = try FileOperations.createFolder(named: name, in: directory)
            return FileOperations.Outcome(undo: try? UndoStep(source: url, destination: nil))
        }
    }
    @objc func copyItems() { transfer(move: false) }
    @objc func moveItems() { transfer(move: true) }
    func transfer(move: Bool) {
        guard !busy else { return }
        let urls = panes[active].selected
        guard !urls.isEmpty else { operationStatus.stringValue = "Seleziona uno o più elementi nel pannello attivo."; return }
        let destinationIndex = destination.indexOfSelectedItem
        guard panes.indices.contains(destinationIndex), destinationIndex != active else {
            operationStatus.stringValue = "La destinazione coincide con il pannello attivo: scegli un altro pannello."; return
        }
        let target = panes[destinationIndex].directory
        let alert = NSAlert(); alert.messageText = "\(move ? "Spostare" : "Copiare") \(elementi(urls.count))?"
        alert.informativeText = "Da: \(panes[active].directory.path)\nA: \(target.path)\nI file già presenti vengono saltati, mai sostituiti."
        alert.addButton(withTitle: move ? "Sposta" : "Copia"); alert.addButton(withTitle: "Annulla")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        runItems(urls, label: move ? "Spostamento" : "Copia", skipConflicts: true) { url, control in
            try FileOperations.transfer(url, to: target, move: move, control: control)
        }
    }
    func runItems(_ urls: [URL], label: String, recordUndo: Bool = true, skipConflicts: Bool = false, onFinished: ((Int) -> Void)? = nil, action: @escaping (URL, TransferControl) throws -> FileOperations.Outcome) {
        guard !busy else { operationStatus.stringValue = "Attendi o annulla l'operazione in corso."; return }
        let control = TransferControl(); currentControl = control
        operationLabel = label; operationTotal = urls.count; operationCompleted = 0
        mutationControls.forEach { $0.isEnabled = false }; cancelButton.isEnabled = true
        operationStatus.stringValue = "\(label) in corso…"
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, let token = self.currentControl else { return }
            if token.isCancelled { return }
            let progress = token.progress
            let bytes = progress.bytes > 0 ? " · \(ByteCountFormatter.string(fromByteCount: progress.bytes, countStyle: .file)) nel file" : ""
            self.operationStatus.stringValue = "\(self.operationLabel): \(self.operationCompleted)/\(self.operationTotal) · \(progress.file)\(bytes)"
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var completed = 0
            var failure: Error?
            var warnings: [String] = []
            var receipts: [UndoStep] = []
            var unrecorded = false
            var skipped: [String] = []
            for url in urls {
                do {
                    try control.checkCancellation(); control.report(file: url.lastPathComponent, bytes: 0)
                    let outcome = try action(url, control); completed += 1
                    if let receipt = outcome.undo { receipts.append(receipt) } else { unrecorded = true }
                    warnings.append(contentsOf: outcome.warnings)
                    let count = completed
                    DispatchQueue.main.async { self.operationCompleted = count }
                    if !warnings.isEmpty { break }
                }
                catch {
                    // Nome già presente in destinazione: l'elemento resta com'è e si prosegue con gli altri.
                    let conflict = (error as NSError).domain == "QuadPane" && (error as NSError).code == 3
                    if skipConflicts && conflict { skipped.append(url.lastPathComponent); continue }
                    failure = error; break
                }
            }
            let skippedNames = skipped
            let count = completed; let error = failure; let messages = warnings; let steps = receipts; let barrier = unrecorded
            DispatchQueue.main.async {
                self.progressTimer?.invalidate(); self.progressTimer = nil; self.currentControl = nil
                self.mutationControls.forEach { $0.isEnabled = true }; self.cancelButton.isEnabled = false
                if recordUndo && count > 0 {
                    if barrier { self.undoJournal.removeAll() }
                    else { self.undoJournal.append(UndoBatch(label: label, steps: steps)); if self.undoJournal.count > 20 { self.undoJournal.removeFirst() } }
                }
                onFinished?(count)
                self.reloadAll()
                let cancelled = (error as NSError?)?.domain == NSCocoaErrorDomain && (error as NSError?)?.code == NSUserCancelledError
                let state = cancelled ? "annullata" : error != nil || !messages.isEmpty ? "interrotta" : "completata"
                var summary = "\(label) \(state): \(count)/\(urls.count) elementi completati."
                if !skippedNames.isEmpty {
                    let names = skippedNames.count <= 3 ? ": " + skippedNames.joined(separator: ", ") : ""
                    summary += " \(skippedNames.count) già presenti in destinazione, non sostituiti\(names)."
                }
                self.operationStatus.stringValue = summary
                var details = messages
                if let error, !cancelled { details.append(error.localizedDescription) }
                if !details.isEmpty { self.show(NSError(domain: "QuadPane", code: 9, userInfo: [NSLocalizedDescriptionKey: details.joined(separator: "\n\n")])) }
                if self.exitWhenFinished { self.exitWhenFinished = false; NSApp.terminate(nil) }
            }
        }
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.setActivationPolicy(.regular)
application.delegate = delegate
application.run()
