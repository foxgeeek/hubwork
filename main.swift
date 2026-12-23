import AppKit
import WebKit
import LocalAuthentication
import UniformTypeIdentifiers
import EventKit

class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, NSWindowDelegate, WKScriptMessageHandler, WKUIDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var iconDirectory: String?
    var devProcesses: [String: Process] = [:]

    func logPath(_ name: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folder = home + "/Documents/HubWork/Logs"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return folder + "/" + name
    }

    func panelSettings() -> [String: Bool] {
        guard let resources = Bundle.main.resourcePath,
              let data = try? Data(contentsOf: URL(fileURLWithPath: resources + "/painel-settings.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Bool] else { return [:] }
        return json
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if panelSettings()["auth"] == false {
            setupPanel()
            return
        }
        let context = LAContext()
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "desbloquear o HubWork") { success, _ in
            DispatchQueue.main.async {
                if success {
                    self.setupPanel()
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    func setupPanel() {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "panel")
        let script = WKUserScript(source: """
            document.addEventListener('click', function(e){
              var a = e.target.closest('a[href]');
              if(!a) return;
              var href = a.getAttribute('href');
              if(/^(file:|vscode:|cursor:|orca-panel:|painel-update:|painel-rebuild:|painel-app:|painel-chrome:|painel-workspace:|painel-dev:|painel-local-stop:|painel-local-refresh:|painel-settings:|painel-icon-dir:|obsidian:|https?:)/.test(href)){
                e.preventDefault();
                window.webkit.messageHandlers.panel.postMessage(href);
              }
            }, true);
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(script)
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 860), configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.autoresizingMask = [.width, .height]

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 860),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "HubWork"
        window.minSize = NSSize(width: 900, height: 600)
        window.contentView = webView
        window.center()
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let resourcePath = Bundle.main.resourcePath {
            let index = URL(fileURLWithPath: resourcePath).appendingPathComponent("painel.html")
            let render = URL(fileURLWithPath: resourcePath).appendingPathComponent("painel-render.html")
            if let current = try? String(contentsOf: index, encoding: .utf8) {
                try? injectNotifications(into: injectChromeProfiles(into: current)).write(to: render, atomically: true, encoding: .utf8)
            }
            WKWebsiteDataStore.default().removeData(ofTypes: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache], modifiedSince: .distantPast) { [weak self] in self?.webView.load(URLRequest(url: render, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)) }
        }
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let dummy = "var NOTIF_COUNTS = /*NOTIF_COUNTS*/{}; var NOTIF_LIST=/*NOTIF_LIST*/[]; var LOCAL_SERVERS=/*LOCAL_SERVERS*/[]; var DAY_SUMMARY=/*DAY_SUMMARY*/{};"
            let filled = self.injectNotifications(into: dummy)
            self.webView.evaluateJavaScript(filled + ";if(window.renderNotifications)window.renderNotifications(NOTIF_LIST);", completionHandler: nil)
        }
    }


    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.allowedContentTypes = [.image]
        if let dir = iconDirectory {
            panel.directoryURL = URL(fileURLWithPath: (dir as NSString).expandingTildeInPath)
        }
        panel.begin { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let href = message.body as? String, let url = URL(string: href) else { return }
        handlePanelURL(url)
    }


    func devChoicesPath() -> String {
        (Bundle.main.resourcePath ?? "") + "/painel-dev-paths.json"
    }
    func savedDevPath(for project: String) -> String? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: devChoicesPath())),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return nil }
        return json[project]
    }
    func saveDevPath(_ path: String, for project: String) {
        var json: [String: String] = [:]
        if let data = try? Data(contentsOf: URL(fileURLWithPath: devChoicesPath())),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: String] { json = existing }
        json[project] = path
        if let data = try? JSONSerialization.data(withJSONObject: json) {
            try? data.write(to: URL(fileURLWithPath: devChoicesPath()))
        }
    }
    func hasDevScript(_ folder: String) -> Bool {
        let packagePath = folder + "/package.json"
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: packagePath)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let scripts = json["scripts"] as? [String: Any] else { return false }
        return scripts["dev"] != nil
    }
    func findDevCandidates(in root: String, depth: Int = 0) -> [String] {
        var result: [String] = []
        if hasDevScript(root) { result.append(root) }
        guard depth < 2 else { return result }
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        for entry in entries where !entry.hasPrefix(".") && entry != "node_modules" {
            let child = root + "/" + entry
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: child, isDirectory: &isDirectory), isDirectory.boolValue {
                result.append(contentsOf: findDevCandidates(in: child, depth: depth + 1))
            }
        }
        return result
    }
    func resolveDevPath(project: String, fallback: String, completion: @escaping (String?) -> Void) {
        if let saved = savedDevPath(for: project), hasDevScript(saved) {
            completion(saved)
            return
        }
        let candidates = findDevCandidates(in: fallback)
        if candidates.count == 1 {
            saveDevPath(candidates[0], for: project)
            completion(candidates[0])
            return
        }
        DispatchQueue.main.async {
            let panel = NSOpenPanel()
            panel.title = candidates.isEmpty ? "Escolhe a pasta do servidor de \(project)" : "Qual pasta roda o servidor de \(project)?"
            panel.message = candidates.isEmpty ? "Não achei package.json com script dev neste projeto." : "Achei mais de um package.json com script dev."
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.directoryURL = URL(fileURLWithPath: fallback)
            panel.begin { response in
                guard response == .OK, let chosen = panel.url?.path else {
                    completion(nil)
                    return
                }
                self.saveDevPath(chosen, for: project)
                completion(chosen)
            }
        }
    }

    func scanLocalServers() -> [[String: String]] {
        var localServers: [[String: String]] = []
        let lsof = Process()
        lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        lsof.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"]
        let lsofPipe = Pipe()
        lsof.standardOutput = lsofPipe
        lsof.standardError = Pipe()
        if (try? lsof.run()) != nil {
            let raw = lsofPipe.fileHandleForReading.readDataToEndOfFile()
            lsof.waitUntilExit()
            let text = String(data: raw, encoding: .utf8) ?? ""
            var pid = ""
            var command = ""
            var seenPorts = Set<String>()
            for line in text.split(separator: "\n") {
                if line.hasPrefix("p") { pid = String(line.dropFirst()) }
                else if line.hasPrefix("c") { command = String(line.dropFirst()) }
                else if line.hasPrefix("n") {
                    let value = String(line.dropFirst())
                    guard let port = value.split(separator: ":").last.map(String.init),
                          Int(port) != nil, !seenPorts.contains(port),
                          !["3306","3307","5000","5432","5433","6379","7000","9000","9001","27017"].contains(port),
                          !["ControlCenter","rapportd"].contains(command) else { continue }
                    seenPorts.insert(port)
                    var projectName = command
                    let cwdTask = Process()
                    cwdTask.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
                    cwdTask.arguments = ["-a", "-p", pid, "-d", "cwd", "-Fn"]
                    let cwdPipe = Pipe()
                    cwdTask.standardOutput = cwdPipe
                    cwdTask.standardError = Pipe()
                    if (try? cwdTask.run()) != nil {
                        let cwdRaw = cwdPipe.fileHandleForReading.readDataToEndOfFile()
                        cwdTask.waitUntilExit()
                        let cwdText = String(data: cwdRaw, encoding: .utf8) ?? ""
                        if let cwdLine = cwdText.split(separator: "\n").first(where: { $0.hasPrefix("n/") }) {
                            let cwd = String(cwdLine.dropFirst())
                            let folder = cwd.split(separator: "/").last.map(String.init) ?? command
                            if !folder.isEmpty { projectName = folder }
                            if let data = try? Data(contentsOf: URL(fileURLWithPath: cwd + "/package.json")),
                               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                               let packageName = json["name"] as? String, !packageName.isEmpty {
                                projectName = packageName
                            }
                        }
                    }
                    localServers.append(["name": projectName, "port": port, "pid": pid, "url": "http://localhost:" + port])
                }
            }
            localServers.sort { (Int($0["port"] ?? "0") ?? 0) < (Int($1["port"] ?? "0") ?? 0) }
        }
        return localServers
    }

    func handlePanelURL(_ url: URL) {
        let scheme = url.scheme ?? ""
        if scheme == "painel-settings" {
            if let json = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "json" })?.value,
               let resources = Bundle.main.resourcePath {
                try? json.write(toFile: resources + "/painel-settings.json", atomically: true, encoding: .utf8)
            }
            return
        }
        if scheme == "painel-icon-dir" {
            iconDirectory = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "path" })?.value
            return
        }
        if scheme == "painel-workspace" {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let path = items.first(where: { $0.name == "path" })?.value ?? ""
            let site = items.first(where: { $0.name == "site" })?.value
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            if let cursor = URL(string: "cursor://file" + path), NSWorkspace.shared.open(cursor) {
                // Cursor abriu o projeto
            } else if let vscode = URL(string: "vscode://file" + path) {
                NSWorkspace.shared.open(vscode)
            }
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
            task.arguments = ["/bin/zsh", "-lc", "orca open --json >/dev/null 2>&1; orca repo add --path \"$1\" --json >/dev/null 2>&1; orca open --json >/dev/null 2>&1", "painel-workspace", path]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try? task.run()
            if let site = site, let siteURL = URL(string: site) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSWorkspace.shared.open(siteURL) }
            }
            return
        }
        if scheme == "painel-dev" {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let path = items.first(where: { $0.name == "path" })?.value ?? ""
            let name = items.first(where: { $0.name == "name" })?.value ?? ""
            let resolved = items.first(where: { $0.name == "resolved" })?.value == "1"
            if !resolved, devProcesses[path]?.isRunning != true {
                resolveDevPath(project: name, fallback: path) { [weak self] chosen in
                    guard let self = self else { return }
                    guard let chosen = chosen else {
                        DispatchQueue.main.async {
                            let js = "window.devFailed && window.devFailed(\(name.debugDescription))"
                            self.webView.evaluateJavaScript(js, completionHandler: nil)
                        }
                        return
                    }
                    var components = URLComponents()
                    components.scheme = "painel-dev"
                    components.host = "toggle"
                    components.queryItems = [
                        URLQueryItem(name: "path", value: chosen),
                        URLQueryItem(name: "name", value: name),
                        URLQueryItem(name: "resolved", value: "1")
                    ]
                    if let next = components.url { self.handlePanelURL(next) }
                }
                return
            }
            if let running = devProcesses[path], running.isRunning {
                running.terminate()
                devProcesses[path] = nil
            } else {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/bin/zsh")
                task.arguments = ["-lic", "export PATH=/opt/homebrew/bin:/usr/local/bin:$PATH; cd \"$1\" && if [ -s \"$HOME/.nvm/nvm.sh\" ]; then source \"$HOME/.nvm/nvm.sh\"; if [ -f .nvmrc ]; then nvm use >/dev/null 2>&1; else nvm use default >/dev/null 2>&1; fi; fi; npm run dev", "painel-dev", path]
                let pipe = Pipe()
                task.standardOutput = pipe
                task.standardError = pipe
                var opened = false
                var buffer = ""
                pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                    let data = handle.availableData
                    guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
                    let clean = text.replacingOccurrences(of: "\u{001B}\\[[0-9;]*m", with: "", options: .regularExpression)
                    buffer += clean
                    guard !opened,
                          let regex = try? NSRegularExpression(pattern: "https?://(?:localhost|127\\.0\\.0\\.1|0\\.0\\.0\\.0|\\[::1\\]):[0-9]+[^\\s]*"),
                          let match = regex.firstMatch(in: buffer, range: NSRange(buffer.startIndex..., in: buffer)),
                          let range = Range(match.range, in: buffer) else { return }
                    opened = true
                    let serverURL = String(buffer[range]).replacingOccurrences(of: "0.0.0.0", with: "localhost")
                    DispatchQueue.main.async {
                        let cleanURL = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: ".,;)"))
                        if self?.panelSettings()["logs"] != false {
                            try? ("abrindo: " + cleanURL).write(toFile: self?.logPath("painel-dev.log") ?? "", atomically: true, encoding: .utf8)
                        }
                        let js = "window.devStarted && window.devStarted(\(name.debugDescription), \(cleanURL.debugDescription))"
                        self?.webView.evaluateJavaScript(js, completionHandler: nil)
                    }
                }
                task.terminationHandler = { [weak self] _ in
                    pipe.fileHandleForReading.readabilityHandler = nil
                    if !opened {
                        DispatchQueue.main.async {
                            let js = "window.devFailed && window.devFailed(\(name.debugDescription))"
                            self?.webView.evaluateJavaScript(js, completionHandler: nil)
                        }
                    }
                }
                try? task.run()
                devProcesses[path] = task
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
                    guard !opened else { return }
                    let home = FileManager.default.homeDirectoryForCurrentUser.path
                    if self?.panelSettings()["logs"] != false {
                        try? buffer.write(toFile: self?.logPath("painel-dev.log") ?? "", atomically: true, encoding: .utf8)
                    }
                    let js = "window.devFailed && window.devFailed(\(name.debugDescription))"
                    self?.webView.evaluateJavaScript(js, completionHandler: nil)
                }
            }
            return
        }
        if scheme == "painel-local-refresh" {
            DispatchQueue.global().async { [weak self] in
                let servers = self?.scanLocalServers() ?? []
                DispatchQueue.main.async {
                    if let data = try? JSONSerialization.data(withJSONObject: servers),
                       let json = String(data: data, encoding: .utf8) {
                        self?.webView.evaluateJavaScript("window.refreshLocalServers && window.refreshLocalServers(\(json))", completionHandler: nil)
                    }
                }
            }
            return
        }
        if scheme == "painel-local-stop" {
            let pid = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "pid" })?.value ?? ""
            let port = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "port" })?.value ?? ""
            var targetPid = Int32(pid)
            if targetPid == nil, !port.isEmpty {
                let lookup = Process()
                lookup.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
                lookup.arguments = ["-tiTCP:" + port, "-sTCP:LISTEN"]
                let lookupPipe = Pipe()
                lookup.standardOutput = lookupPipe
                lookup.standardError = Pipe()
                if (try? lookup.run()) != nil {
                    let raw = lookupPipe.fileHandleForReading.readDataToEndOfFile()
                    lookup.waitUntilExit()
                    let found = String(data: raw, encoding: .utf8) ?? ""
                    targetPid = found.split(separator: "\n").first.flatMap { Int32($0) }
                }
            }
            if let pidValue = targetPid {
                kill(pidValue, SIGTERM)
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                    if kill(pidValue, 0) == 0 { kill(pidValue, SIGKILL) }
                }
            }
            return
        }
        if scheme == "painel-chrome" {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let profile = items.first(where: { $0.name == "profile" })?.value ?? "Default"
            let target = items.first(where: { $0.name == "url" })?.value ?? "about:blank"
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            if panelSettings()["logs"] != false { try? "perfil=\(profile) url=\(target)".write(toFile: self.logPath("painel-chrome.log"), atomically: true, encoding: .utf8) }
            let chromeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")
                ?? URL(fileURLWithPath: "/Applications/Google Chrome.app")
            let config = NSWorkspace.OpenConfiguration()
            config.arguments = ["--profile-directory=" + profile, target]
            config.createsNewApplicationInstance = true
            config.activates = true
            NSWorkspace.shared.openApplication(at: chromeURL, configuration: config) { _, error in
                if let error = error {
                    try? "erro: \(error.localizedDescription)".write(toFile: self.logPath("painel-chrome.log"), atomically: true, encoding: .utf8)
                }
            }
            return
        }
        if scheme == "painel-app" {
            let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "name" })?.value ?? ""
            let fallback = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "fallback" })?.value
            var launched = NSWorkspace.shared.launchApplication(name)
            if !launched && name == "Google Chat" {
                for bundleId in ["com.google.Chat", "com.google.chat", "com.google.Chrome.app.mdpkiolbdkhdjpekfbkbmhigcaggjagi"] {
                    if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                        launched = NSWorkspace.shared.open(appURL)
                        if launched { break }
                    }
                }
            }
            if !launched, let fallback = fallback {
                let domain = URL(string: fallback)?.host ?? ""
                let js = "window.showAppModal && window.showAppModal(\(name.debugDescription), \(fallback.debugDescription), \(domain.debugDescription))"
                DispatchQueue.main.async { self.webView.evaluateJavaScript(js, completionHandler: nil) }
                launched = true
            }
            if !launched {
                let home = FileManager.default.homeDirectoryForCurrentUser.path
                let roots = ["/Applications", home + "/Applications", home + "/Applications/Chrome Apps.localized"]
                var opened = false
                for root in roots where !opened {
                    let entries = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
                    for entry in entries where entry.lowercased().replacingOccurrences(of: " ", with: "").contains(name.lowercased().replacingOccurrences(of: " ", with: "")) {
                        if NSWorkspace.shared.open(URL(fileURLWithPath: root + "/" + entry)) { opened = true; break }
                    }
                }
                if !opened && name == "Google Chat" {
                    NSWorkspace.shared.open(URL(string: "https://chat.google.com")!)
                }
            }
            return
        }
        if scheme == "painel-rebuild" {
            let appPath = Bundle.main.bundlePath
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/zsh")
            task.arguments = ["-lc",
                "mkdir -p \"$HOME/Documents/HubWork/Logs\"; swiftc -O \"$1/Contents/Resources/main.swift\" -o /tmp/HubWork.new > \"$HOME/Documents/HubWork/Logs/painel-rebuild.log\" 2>&1 && mv /tmp/HubWork.new \"$1/Contents/MacOS/HubWork\" && chmod +x \"$1/Contents/MacOS/HubWork\" && xattr -cr \"$1\"; dot_clean -m \"$1\" 2>/dev/null; xattr -dr com.apple.FinderInfo \"$1\" 2>/dev/null; codesign --force --deep --sign \"HubWork Local\" --identifier com.hubwork.app \"$1\" >/dev/null 2>&1 || codesign --force --deep --sign - --identifier com.hubwork.app \"$1\" >/dev/null 2>&1; nohup /bin/zsh -lc 'sleep 2; open \"$1\"' painel-reopen \"$1\" >/dev/null 2>&1 &",
                "painel-rebuild", appPath]
            task.terminationHandler = { _ in
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            try? task.run()
            return
        }
        if scheme == "painel-notif-refresh" {
            let dummy = "var NOTIF_COUNTS = /*NOTIF_COUNTS*/{}; var NOTIF_LIST=/*NOTIF_LIST*/[]; var LOCAL_SERVERS=/*LOCAL_SERVERS*/[]; var DAY_SUMMARY=/*DAY_SUMMARY*/{};"
            let filled = injectNotifications(into: dummy)
            webView.evaluateJavaScript(filled + ";if(window.renderNotifications)window.renderNotifications(NOTIF_LIST);", completionHandler: nil)
            return
        }
        if scheme == "painel-refresh" {
            if let resourcePath = Bundle.main.resourcePath {
                let index = URL(fileURLWithPath: resourcePath).appendingPathComponent("painel.html")
                let render = URL(fileURLWithPath: resourcePath).appendingPathComponent("painel-render.html")
                if let current = try? String(contentsOf: index, encoding: .utf8) {
                    try? injectNotifications(into: injectChromeProfiles(into: current)).write(to: render, atomically: true, encoding: .utf8)
                }
                webView.loadFileURL(render, allowingReadAccessTo: URL(fileURLWithPath: resourcePath))
            }
            return
        }
        if scheme == "painel-update" {
            updateProjectList()
            return
        }
        if scheme == "orca-panel" {
            let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "path" })?.value ?? ""
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
            task.arguments = ["/bin/zsh", "-lc",
                "orca open --json >/dev/null 2>&1; orca repo add --path \"$1\" --json >/dev/null 2>&1; orca open --json >/dev/null 2>&1",
                "orca-panel", path]
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try? task.run()
            window.makeKeyAndOrderFront(nil)
            return
        }
        if scheme == "file" {
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open(url)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url,
           navigationAction.navigationType == .linkActivated {
            let scheme = url.scheme ?? ""
            if scheme == "file" && url.lastPathComponent == "painel.html" {
                decisionHandler(.allow)
                return
            }
            if ["file", "vscode", "cursor", "obsidian", "http", "https", "orca-panel", "painel-update", "painel-rebuild", "painel-app", "painel-chrome", "painel-workspace", "painel-dev", "painel-local-stop", "painel-local-refresh", "painel-settings", "painel-icon-dir", "painel-refresh", "painel-notif-refresh"].contains(scheme) {
                handlePanelURL(url)
                decisionHandler(.cancel)
                return
            }
        }
        decisionHandler(.allow)
    }




    func collectBookmarks(node: [String: Any], folder: String, into: inout [[String: String]]) {
        if into.count >= 400 { return }
        let type = node["type"] as? String ?? ""
        if type == "url", let url = node["url"] as? String, url.hasPrefix("http") {
            into.append(["name": (node["name"] as? String) ?? url, "url": url, "folder": folder])
            return
        }
        let name = (node["name"] as? String) ?? ""
        let nextFolder = folder.isEmpty ? name : (name.isEmpty ? folder : folder + " / " + name)
        if let children = node["children"] as? [[String: Any]] {
            for child in children { collectBookmarks(node: child, folder: nextFolder, into: &into) }
        }
    }

    func bookmarks(forProfile dir: String, home: String) -> [[String: String]] {
        let path = home + "/Library/Application Support/Google/Chrome/" + dir + "/Bookmarks"
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = root["roots"] as? [String: Any] else { return [] }
        var result: [[String: String]] = []
        for key in ["bookmark_bar", "other", "synced"] {
            if let node = roots[key] as? [String: Any] {
                collectBookmarks(node: node, folder: "", into: &result)
            }
        }
        return result
    }


    func profileIcon(dir: String, info: [String: Any], home: String) -> String {
        let base = home + "/Library/Application Support/Google/Chrome/" + dir + "/"
        var candidates = ["Google Profile Picture.png", "gaia_picture.png", "Profile Picture.png"]
        if let file = info["gaia_picture_file_name"] as? String, !file.isEmpty {
            candidates.insert(file, at: 0)
        }
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: base)) ?? []
        for entry in entries where entry.lowercased().hasSuffix(".png") {
            let lower = entry.lowercased()
            if lower.contains("profile") || lower.contains("gaia") || lower.contains("avatar") {
                candidates.append(entry)
            }
        }
        for candidate in candidates {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: base + candidate)), data.count < 500_000 {
                return "data:image/png;base64," + data.base64EncodedString()
            }
        }
        return ""
    }


    func injectNotifications(into html: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let db = home + "/Library/Group Containers/group.com.apple.usernoted/db2/db"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        task.arguments = ["-readonly", db, "SELECT app.identifier, COUNT(*) FROM record JOIN app ON record.app_id = app.app_id GROUP BY app.identifier;"]
        let pipe = Pipe()
        task.standardOutput = pipe
        let errPipe = Pipe(); task.standardError = errPipe
        var counts: [String: Int] = [:]
        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if panelSettings()["logs"] != false { try? (output + errText).write(toFile: logPath("painel-notif.log"), atomically: true, encoding: .utf8) }
            let mapping = ["claude": "Claude", "chatgpt": "ChatGPT", "openai": "ChatGPT", "muse": "Muse", "endo": "Muse", "anthropic": "Claude", "orca": "Orca", "google.chat": "Google Chat", "chat.google": "Google Chat", "mdpkiolbdkhdjpekfbkbmhigcaggjagi": "Google Chat"]
            for line in output.split(separator: "\n") {
                let parts = line.split(separator: "|")
                guard parts.count == 2, let count = Int(parts[1]) else { continue }
                let identifier = parts[0].lowercased()
                for (key, name) in mapping where identifier.contains(key) {
                    counts[name, default: 0] += count
                }
            }
        } catch {
            try? "erro: \(error.localizedDescription)".write(toFile: logPath("painel-notif.log"), atomically: true, encoding: .utf8)
        }
        var notifList: [[String: String]] = []
        let listTask = Process()
        listTask.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        listTask.arguments = ["-readonly", db, "SELECT app.identifier, hex(record.data) FROM record JOIN app ON record.app_id = app.app_id ORDER BY record.delivered_date DESC LIMIT 60;"]
        let listPipe = Pipe()
        listTask.standardOutput = listPipe
        listTask.standardError = Pipe()
        if (try? listTask.run()) != nil {
            let raw = listPipe.fileHandleForReading.readDataToEndOfFile()
            listTask.waitUntilExit()
            let text = String(data: raw, encoding: .utf8) ?? ""
            let mapping = ["claude": "Claude", "chatgpt": "ChatGPT", "openai": "ChatGPT", "muse": "Muse", "endo": "Muse", "anthropic": "Claude", "orca": "Orca", "google.chat": "Google Chat", "chat.google": "Google Chat", "mdpkiolbdkhdjpekfbkbmhigcaggjagi": "Google Chat"]
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "|", maxSplits: 2)
                guard parts.count == 3 else { continue }
                let identifier = parts[0].lowercased()
                guard let appName = mapping.first(where: { identifier.contains($0.key) })?.value else { continue }
                let hex = String(parts[1]).trimmingCharacters(in: .whitespaces)
                var bytes: [UInt8] = []
                var idx = hex.startIndex
                while idx < hex.endIndex {
                    let next = hex.index(idx, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
                    if let b = UInt8(hex[idx..<next], radix: 16) { bytes.append(b) }
                    idx = next
                }
                var title = ""; var body = ""
                if let plist = try? PropertyListSerialization.propertyList(from: Data(bytes), options: [], format: nil) {
                    func walk(_ value: Any, key: String) {
                        if let dict = value as? [String: Any] {
                            for (k, v) in dict { walk(v, key: k.lowercased()) }
                        } else if let arr = value as? [Any] {
                            for v in arr { walk(v, key: key) }
                        } else if let str = value as? String, str.count > 2 {
                            if key.contains("titl") && title.isEmpty { title = str }
                            else if (key.contains("body") || key.contains("subt") || key.contains("text")) && body.isEmpty { body = str }
                            else if str.count > body.count && str.count > 12 && !str.contains("com.") && !str.hasPrefix("idle-") && !str.hasPrefix("turn.") && !str.contains("assistant-msg") && str.range(of: "^[0-9a-fA-F-]{36}$", options: .regularExpression) == nil && str.range(of: "^[A-Za-z0-9_.-]+-[0-9a-fA-F-]{20,}$", options: .regularExpression) == nil { body = str }
                        }
                    }
                    walk(plist, key: "")
                }
                notifList.append(["app": appName, "when": "recente", "title": title.isEmpty ? appName : title, "body": body])
                if notifList.count >= 20 { break }
            }
        }
        let localServers = scanLocalServers()
        var daySummary: [String: String] = [:]
        let store = EKEventStore()
        let semaphore = DispatchSemaphore(value: 0)
        store.requestFullAccessToEvents { granted, _ in
            if granted {
                let now = Date()
                let end = Calendar.current.date(byAdding: .hour, value: 12, to: now) ?? now
                let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
                if let event = store.events(matching: predicate).filter({ !$0.isAllDay }).sorted(by: { $0.startDate < $1.startDate }).first {
                    let formatter = DateFormatter()
                    formatter.locale = Locale(identifier: "pt_BR")
                    formatter.dateFormat = "HH:mm"
                    daySummary["event"] = event.title ?? "Reunião"
                    daySummary["eventSub"] = "Hoje às " + formatter.string(from: event.startDate)
                }
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 2)
        var gitStatus: [String: [String: Any]] = [:]
        var codeProjects: [String: Bool] = [:]
        if html.contains("/*GIT_STATUS*/") {
            var seenPaths = Set<String>()
            var gitPaths: [String] = []
            if let pathRegex = try? NSRegularExpression(pattern: "path:\"(~/[^\"]+)\"") {
                for match in pathRegex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                    guard let r = Range(match.range(at: 1), in: html) else { continue }
                    let rel = String(html[r])
                    if !seenPaths.contains(rel) { seenPaths.insert(rel); gitPaths.append(rel) }
                }
                let gitLock = NSLock()
                DispatchQueue.concurrentPerform(iterations: gitPaths.count) { idx in
                    let rel = gitPaths[idx]
                    let full = home + String(rel.dropFirst())
                    let isCode = FileManager.default.fileExists(atPath: full + "/.git") || FileManager.default.fileExists(atPath: full + "/package.json")
                    gitLock.lock(); codeProjects[rel] = isCode; gitLock.unlock()
                    guard FileManager.default.fileExists(atPath: full + "/.git") else { return }
                    func git(_ args: [String]) -> String {
                        let t = Process(); t.executableURL = URL(fileURLWithPath: "/usr/bin/git")
                        t.arguments = ["-C", full] + args
                        let p = Pipe(); t.standardOutput = p; t.standardError = Pipe()
                        guard (try? t.run()) != nil else { return "" }
                        let d = p.fileHandleForReading.readDataToEndOfFile(); t.waitUntilExit()
                        return String(data: d, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    }
                    let branch = git(["branch", "--show-current"])
                    let dirtyText = git(["status", "--porcelain"])
                    let dirty = dirtyText.isEmpty ? 0 : dirtyText.split(separator: "\n").count
                    gitLock.lock(); gitStatus[rel] = ["branch": branch.isEmpty ? "HEAD" : branch, "dirty": dirty]; gitLock.unlock()
                }
            }
        }
        var result = html
        if let listData = try? JSONSerialization.data(withJSONObject: notifList),
           let listJSON = String(data: listData, encoding: .utf8),
           let regex = try? NSRegularExpression(pattern: "/\\*NOTIF_LIST\\*/\\[.*?\\](?=;)", options: [.dotMatchesLineSeparators]) {
            result = result.replacingOccurrences(of: "/*NOTIF_LIST*/[]", with: listJSON)
        }
        if let localData = try? JSONSerialization.data(withJSONObject: localServers),
           let localJSON = String(data: localData, encoding: .utf8),
           let regex = try? NSRegularExpression(pattern: "/\\*LOCAL_SERVERS\\*/\\[.*?\\](?=;)", options: [.dotMatchesLineSeparators]) {
            result = regex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result), withTemplate: NSRegularExpression.escapedTemplate(for: localJSON))
        }
        if let dayData = try? JSONSerialization.data(withJSONObject: daySummary),
           let dayJSON = String(data: dayData, encoding: .utf8),
           let regex = try? NSRegularExpression(pattern: "/\\*DAY_SUMMARY\\*/\\{.*?\\}(?=;)", options: [.dotMatchesLineSeparators]) {
            result = regex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result), withTemplate: NSRegularExpression.escapedTemplate(for: dayJSON))
        }
        if let codeData = try? JSONSerialization.data(withJSONObject: codeProjects), let codeJSON = String(data: codeData, encoding: .utf8) { result = result.replacingOccurrences(of: "/*CODE_PROJECTS*/{}", with: codeJSON) }
        if let gitData = try? JSONSerialization.data(withJSONObject: gitStatus), let gitJSON = String(data: gitData, encoding: .utf8) { result = result.replacingOccurrences(of: "/*GIT_STATUS*/{}", with: gitJSON) }
        guard let jsonData = try? JSONSerialization.data(withJSONObject: counts),
              let json = String(data: jsonData, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: "/\\*NOTIF_COUNTS\\*/\\{.*?\\}(?=;)", options: [.dotMatchesLineSeparators]) else { return result }
        let range = NSRange(result.startIndex..., in: result)
        return result.replacingOccurrences(of: "/*NOTIF_COUNTS*/{}", with: json)
    }

    func injectChromeProfiles(into html: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let localState = home + "/Library/Application Support/Google/Chrome/Local State"
        var profiles: [[String: Any]] = []
        var debug = ""
        if let data = try? Data(contentsOf: URL(fileURLWithPath: localState)),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let profile = root["profile"] as? [String: Any],
           let infoCache = profile["info_cache"] as? [String: Any] {
            for dir in infoCache.keys.sorted() {
                let info = infoCache[dir] as? [String: Any] ?? [:]
                let name = (info["name"] as? String) ?? dir
                let email = (info["user_name"] as? String) ?? ""
                profiles.append(["dir": dir, "name": name, "email": email, "icon": profileIcon(dir: dir, info: info, home: home), "bookmarks": bookmarks(forProfile: dir, home: home)])
            }
            debug = "local-state ok: \(profiles.count) perfis"
        } else {
            debug = "local-state ilegivel, tentando pastas"
            let chromeDir = home + "/Library/Application Support/Google/Chrome"
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: chromeDir)) ?? []
            debug += " entries=\(entries.count)"
            for dir in entries.sorted() where dir == "Default" || dir.hasPrefix("Profile ") {
                var name = dir
                var email = ""
                let prefsPath = chromeDir + "/" + dir + "/Preferences"
                if let data = try? Data(contentsOf: URL(fileURLWithPath: prefsPath)),
                   let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let profile = root["profile"] as? [String: Any] {
                    name = (profile["name"] as? String) ?? dir
                    email = (profile["user_name"] as? String) ?? ""
                }
                profiles.append(["dir": dir, "name": name, "email": email, "icon": profileIcon(dir: dir, info: [:], home: home), "bookmarks": bookmarks(forProfile: dir, home: home)])
            }
            debug += " perfis=\(profiles.count)"
        }
        if panelSettings()["logs"] != false { try? debug.write(toFile: logPath("painel-profiles.log"), atomically: true, encoding: .utf8) }
        let cachePath = (Bundle.main.resourcePath ?? home) + "/profiles-cache.json"
        if profiles.isEmpty, let cached = try? Data(contentsOf: URL(fileURLWithPath: cachePath)),
           let cachedProfiles = try? JSONSerialization.jsonObject(with: cached) as? [[String: Any]], !cachedProfiles.isEmpty {
            profiles = cachedProfiles
        }
        if !profiles.isEmpty, let cacheData = try? JSONSerialization.data(withJSONObject: profiles) {
            try? cacheData.write(to: URL(fileURLWithPath: cachePath))
        }
        guard let jsonData = try? JSONSerialization.data(withJSONObject: profiles),
              let json = String(data: jsonData, encoding: .utf8) else { return html }
        if let regex = try? NSRegularExpression(pattern: "/\\*CHROME_PROFILES\\*/\\[.*?\\](?=;)", options: [.dotMatchesLineSeparators]) {
            let range = NSRange(html.startIndex..., in: html)
            return regex.stringByReplacingMatches(in: html, range: range, withTemplate: "/*CHROME_PROFILES*/" + NSRegularExpression.escapedTemplate(for: json))
        }
        return html
    }

    func embedExistingIcons(in html: String, home: String) -> String {
        var result = html
        let candidates = ["icon.png", "icon.svg", "logo.png", "logo.svg", "favicon.ico", "favicon.png",
                          "public/favicon.ico", "public/favicon.png", "public/icon.png", "public/logo.png", "public/logo.svg",
                          "app/favicon.ico", "src/assets/logo.png", "src/assets/logo.svg", "assets/icon.png", "assets/logo.png"]
        guard let regex = try? NSRegularExpression(pattern: "name:\"([^\"]+)\"(, icon:\"[^\"]+\")?, tag:") else { return result }
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result)).reversed()
        for match in matches where match.range(at: 2).location == NSNotFound {
            guard let nameRange = Range(match.range(at: 1), in: result) else { continue }
            let name = String(result[nameRange])
            // find this item's path in the same object (search forward a bit)
            let tail = String(result[nameRange.upperBound...].prefix(600))
            guard let pathRegex = try? NSRegularExpression(pattern: "path:\"(~/[^\"]+)\""),
                  let pm = pathRegex.firstMatch(in: tail, range: NSRange(tail.startIndex..., in: tail)),
                  let pr = Range(pm.range(at: 1), in: tail) else { continue }
            let rel = String(tail[pr])
            let full = home + String(rel.dropFirst())
            for candidate in candidates {
                let iconPath = full + "/" + candidate
                if let data = try? Data(contentsOf: URL(fileURLWithPath: iconPath)), data.count < 300_000 {
                    let mime = candidate.hasSuffix(".svg") ? "image/svg+xml" : (candidate.hasSuffix(".ico") ? "image/x-icon" : "image/png")
                    let icon = ", icon:\"data:\(mime);base64,\(data.base64EncodedString())\""
                    result.insert(contentsOf: icon, at: result.index(after: nameRange.upperBound))
                    break
                }
            }
            _ = name
        }
        return result
    }

    func updateProjectList() {
        guard let resourcePath = Bundle.main.resourcePath else { return }
        let indexURL = URL(fileURLWithPath: resourcePath).appendingPathComponent("painel.html")
        guard var html = try? String(contentsOf: indexURL, encoding: .utf8) else { return }
        html = embedExistingIcons(in: html, home: FileManager.default.homeDirectoryForCurrentUser.path)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var existing = Set<String>()
        if let regex = try? NSRegularExpression(pattern: "path:\"(~/[^\"]+)\"") {
            let range = NSRange(html.startIndex..., in: html)
            for match in regex.matches(in: html, range: range) {
                if let r = Range(match.range(at: 1), in: html) { existing.insert(String(html[r])) }
            }
        }
        var newItems: [String] = []
        for base in ["pessoal", "orca", "projetos"] {
            let dir = home + "/" + base
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            for entry in entries.sorted() where !entry.hasPrefix(".") {
                var isDir: ObjCBool = false
                let full = dir + "/" + entry
                guard FileManager.default.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue else { continue }
                let rel = "~/" + base + "/" + entry
                if existing.contains(rel) { continue }
                let name = entry.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
                    .split(separator: " ").map { String($0).capitalized }.joined(separator: " ")
                let safeName = name.replacingOccurrences(of: "\"", with: "")
                let iconCandidates = ["icon.png", "favicon.ico", "public/favicon.ico", "public/icon.png", "logo.png", "public/logo.png", "src/assets/logo.png"]
                var iconField = ""
                for candidate in iconCandidates {
                    let iconPath = full + "/" + candidate
                    if FileManager.default.fileExists(atPath: iconPath) {
                        iconField = ", icon:\"file://\(iconPath)\""
                        break
                    }
                }
                newItems.append("    { name:\"\(safeName)\"\(iconField), tag:\"Novo\", desc:\"Detectado na atualização manual da lista.\", path:\"\(rel)\" }")
            }
        }
        try? html.write(to: indexURL, atomically: true, encoding: .utf8)
        if !newItems.isEmpty {
            if html.contains("/*NOVOS_ITEMS*/") {
                html = html.replacingOccurrences(of: "/*NOVOS_ITEMS*/",
                    with: newItems.joined(separator: ",\n") + ",\n/*NOVOS_ITEMS*/")
            } else {
                let section = "  { id:\"novos\", title:\"Novos detectados\", items:[\n"
                    + newItems.joined(separator: ",\n") + ",\n/*NOVOS_ITEMS*/\n  ]},\n"
                html = html.replacingOccurrences(of: "  { id:\"atalhos\"", with: section + "  { id:\"atalhos\"")
            }
            try? html.write(to: indexURL, atomically: true, encoding: .utf8)
        }
        let renderURL = URL(fileURLWithPath: resourcePath).appendingPathComponent("painel-render.html")
        try? injectNotifications(into: injectChromeProfiles(into: html)).write(to: renderURL, atomically: true, encoding: .utf8)
        webView.load(URLRequest(url: renderURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData))
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
