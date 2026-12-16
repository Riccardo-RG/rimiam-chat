part of 'incoming_share_host.dart';

// A share extension cannot open the containing app. It deposits one protected,
// expiring draft under the last signed-in account. Opening RIMIAM consumes it.
Future<void> _configureAppleShare(
  Directory host,
  String appId,
  HostChange change,
) async {
  final folder = await Directory('${host.path}/ios/IncomingShare').create();
  final group = 'group.$appId.share';
  final entitlement =
      '<key>com.apple.security.application-groups</key><array><string>$group</string></array>';
  await change(
    'ios/Runner/LocalTest.entitlements',
    '</dict>',
    '$entitlement</dict>',
  );
  await File('${folder.path}/Share.entitlements').writeAsString(
    '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>$entitlement</dict></plist>\n',
  );
  await File('${folder.path}/Info.plist').writeAsString(_extensionInfo);
  final inbox = _appleInbox.replaceAll('RIMIAM_GROUP', group);
  await File('${folder.path}/ShareController.swift')
      .writeAsString('$inbox\n$_shareController');
  const app = 'ios/Runner/AppDelegate.swift';
  const registration =
      'notifications.start(engineBridge.applicationRegistrar.messenger())';
  await change(
    app,
    registration,
    '$registration\n    bindInbox(engineBridge.applicationRegistrar.messenger())',
  );
  await File('${host.path}/$app')
      .writeAsString('\n$inbox\n$_appleChannel', mode: FileMode.append);

  // The host is regenerated from the pinned Flutter template on every build.
  // Stop on template drift instead of silently omitting the target.
  const path = 'ios/Runner.xcodeproj/project.pbxproj';
  Future<void> add(String section, String entry) {
    final marker = '/* End $section section */';
    return change(path, marker, '$entry\n$marker');
  }

  const extension = 'E04D53001CF9000F007C117D';
  const product = 'E04D53011CF9000F007C117D';
  const swift = 'E04D53021CF9000F007C117D';
  const source = 'E04D53031CF9000F007C117D';
  const bundle = 'E04D53041CF9000F007C117D';
  const settings = 'E04D53051CF9000F007C117D';
  const sources = 'E04D53061CF9000F007C117D';
  const embed = 'E04D53071CF9000F007C117D';
  const dependency = 'E04D53081CF9000F007C117D';
  const proxy = 'E04D53091CF9000F007C117D';

  await add(
    'PBXFileReference',
    '''
    $swift = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = IncomingShare/ShareController.swift; sourceTree = SOURCE_ROOT; };
    $product = {isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; path = RimiamShare.appex; sourceTree = BUILT_PRODUCTS_DIR; };''',
  );
  await add(
    'PBXBuildFile',
    '''
    $source = {isa = PBXBuildFile; fileRef = $swift; };
    $bundle = {isa = PBXBuildFile; fileRef = $product; settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };''',
  );
  await add(
    'PBXContainerItemProxy',
    '''
    $proxy = {isa = PBXContainerItemProxy; containerPortal = 97C146E61CF9000F007C117D; proxyType = 1; remoteGlobalIDString = $extension; remoteInfo = RimiamShare; };''',
  );
  await add(
    'PBXTargetDependency',
    '''
    $dependency = {isa = PBXTargetDependency; target = $extension; targetProxy = $proxy; };''',
  );
  await add(
    'PBXCopyFilesBuildPhase',
    '''
    $embed = {isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ($bundle, ); name = "Embed App Extensions"; runOnlyForDeploymentPostprocessing = 0; };''',
  );
  await add(
    'PBXSourcesBuildPhase',
    '''
    $sources = {isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ($source, ); runOnlyForDeploymentPostprocessing = 0; };''',
  );
  await add('PBXNativeTarget', '''
    $extension = {
      isa = PBXNativeTarget;
      buildConfigurationList = $settings;
      buildPhases = ($sources, );
      buildRules = ();
      dependencies = ();
      name = RimiamShare;
      productName = RimiamShare;
      productReference = $product;
      productType = "com.apple.product-type.app-extension";
    };''');

  final ids = <String>[];
  for (final config in ['Debug', 'Profile', 'Release']) {
    final id = 'E04D531${ids.length}1CF9000F007C117D';
    ids.add(id);
    // Read FLUTTER_BUILD_NAME/NUMBER from the same xcconfig as the host.
    await add('XCBuildConfiguration', '''
    $id = {
      isa = XCBuildConfiguration;
      baseConfigurationReference = 9740EEB31CF90195004384FC;
      buildSettings = {
        APPLICATION_EXTENSION_API_ONLY = YES;
        CODE_SIGN_ENTITLEMENTS = IncomingShare/Share.entitlements;
        INFOPLIST_FILE = IncomingShare/Info.plist;
        LD_RUNPATH_SEARCH_PATHS = ("\$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks", );
        PRODUCT_BUNDLE_IDENTIFIER = $appId.share;
        PRODUCT_NAME = RimiamShare;
        SKIP_INSTALL = YES;
        SWIFT_VERSION = 5.0;
        TARGETED_DEVICE_FAMILY = "1,2";
      };
      name = $config;
    };''');
  }
  await add(
    'XCConfigurationList',
    '''
    $settings = {isa = XCConfigurationList; buildConfigurations = (${ids.join(', ')}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };''',
  );
  for (final (marker, entry) in [
    (
      '331C8082294A63A400263BE5 /* RunnerTests */,',
      '$swift /* ShareController.swift */,',
    ),
    (
      '331C8081294A63A400263BE5 /* RunnerTests.xctest */,',
      '$product /* RimiamShare.appex */,',
    ),
    (
      '331C8080294A63A400263BE5 /* RunnerTests */,',
      '$extension /* RimiamShare */,',
    ),
    (
      '9705A1C41CF9048500538489 /* Embed Frameworks */,',
      '$embed /* Embed App Extensions */,',
    ),
  ]) {
    await change(path, marker, '$entry\n\t\t\t\t$marker');
  }
  const name = '\t\t\t);\n\t\t\tname = Runner;';
  await change(
    path,
    name,
    '\t\t\t\t$dependency /* PBXTargetDependency */,\n$name',
  );
}

const _extensionInfo = r'''<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleDisplayName</key><string>RIMIAM</string>
  <key>CFBundleExecutable</key><string>$(EXECUTABLE_NAME)</string>
  <key>CFBundleIdentifier</key><string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
  <key>CFBundleName</key><string>$(PRODUCT_NAME)</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>$(FLUTTER_BUILD_NAME)</string>
  <key>CFBundleVersion</key><string>$(FLUTTER_BUILD_NUMBER)</string>
  <key>NSExtension</key><dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.share-services</string>
    <key>NSExtensionPrincipalClass</key><string>$(PRODUCT_MODULE_NAME).ShareController</string>
    <key>NSExtensionAttributes</key><dict>
      <key>NSExtensionActivationRule</key><dict>
        <key>NSExtensionActivationSupportsText</key><true/>
        <key>NSExtensionActivationSupportsFileWithMaxCount</key><integer>10</integer>
        <key>NSExtensionActivationSupportsImageWithMaxCount</key><integer>10</integer>
        <key>NSExtensionActivationSupportsWebURLWithMaxCount</key><integer>1</integer>
      </dict>
    </dict>
  </dict>
</dict></plist>''';

const _appleInbox = r'''
import UIKit
import UniformTypeIdentifiers

private struct ShareInbox {
  let owner: URL
  let pending: URL
  init() throws {
    let fm = FileManager.default
    guard let base = fm.containerURL(forSecurityApplicationGroupIdentifier: "RIMIAM_GROUP") else {
      throw CocoaError(.fileNoSuchFile)
    }
    var folder = base.appendingPathComponent("RimiamShare", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try folder.setResourceValues(flags)
    owner = folder.appendingPathComponent("owner")
    pending = folder.appendingPathComponent("draft")
  }

  func currentOwner() -> String? {
    guard let data = try? Data(contentsOf: owner), data.count == 64 else { return nil }
    return String(data: data, encoding: .utf8)
  }

  func hasDraft() -> Bool {
    guard let saved = try? pending.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
    guard (0...600).contains(-saved.timeIntervalSinceNow) else {
      try? FileManager.default.removeItem(at: pending)
      return false
    }
    return true
  }
}
''';

const _appleChannel = r'''
private func bindInbox(_ messenger: FlutterBinaryMessenger) {
  let channel = FlutterMethodChannel(name: "rimiam/incoming_share", binaryMessenger: messenger)
  channel.setMethodCallHandler { call, result in
    do {
      // An unentitled development host should not show a sharing error on
      // every launch. The extension itself explains when a sign-in is needed.
      guard let inbox = try? ShareInbox() else { result(nil); return }
      let fm = FileManager.default
      if call.method == "clear" {
        try? fm.removeItem(at: inbox.owner)
        try? fm.removeItem(at: inbox.pending)
        result(nil)
        return
      }
      guard call.method == "take", let owner = call.arguments as? String, owner.utf8.count == 64 else {
        result(FlutterMethodNotImplemented)
        return
      }
      if inbox.currentOwner() != owner {
        try? fm.removeItem(at: inbox.pending)
        try Data(owner.utf8).write(to: inbox.owner, options: [.atomic, .completeFileProtection])
      }
      guard inbox.hasDraft() else { result(nil); return }
      let data = try Data(contentsOf: inbox.pending)
      try fm.removeItem(at: inbox.pending)
      guard data.count < 9 * 1024 * 1024,
            let draft = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String:Any],
            draft["owner"] as? String == owner,
            let text = draft["text"] as? String,
            let files = draft["files"] as? [[String:Any]] else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let converted = try files.map { file -> [String:Any] in
        guard let name = file["name"] as? String, let data = file["bytes"] as? Data else {
          throw CocoaError(.fileReadCorruptFile)
        }
        return ["name":name, "bytes":FlutterStandardTypedData(bytes:data)]
      }
      result(["text":text, "files":converted])
    } catch {
      result(FlutterError(code: "invalid", message: nil, details: nil))
    }
  }
}
''';
const _shareController = r'''
final class ShareController: UIViewController {
  private let it = Locale.preferredLanguages.first?.hasPrefix("it") == true
  private let message = UILabel()
  private let save = UIButton(configuration: .filled())
  private let cancel = UIButton(configuration: .plain())
  private var files = [[String:Any]]()
  private var text = ""
  private var remaining = 8 * 1024 * 1024
  private var inbox: ShareInbox?
  private var actor: String?

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    let title = UILabel()
    title.text = "RIMIAM"
    title.textAlignment = .center
    title.font = UIFont.preferredFont(forTextStyle: .title2)
    title.adjustsFontForContentSizeCategory = true
    message.text = it ? "Salva per 10 minuti, poi apri RIMIAM per scegliere la chat. Solo tu puoi inviare il messaggio." : "Save for 10 minutes, then open RIMIAM to choose a chat. Only you can send the message."
    message.textAlignment = .center
    message.numberOfLines = 0
    message.font = UIFont.preferredFont(forTextStyle: .body)
    message.adjustsFontForContentSizeCategory = true
    save.setTitle(it ? "Salva come bozza" : "Save as draft", for: .normal)
    cancel.setTitle(it ? "Annulla" : "Cancel", for: .normal)
    save.addTarget(self, action: #selector(start), for: .touchUpInside)
    cancel.addTarget(self, action: #selector(dismissRequest), for: .touchUpInside)
    let stack = UIStackView(arrangedSubviews: [title, message, save, cancel])
    stack.axis = .vertical
    stack.spacing = 16
    let scroll = UIScrollView()
    view.addSubview(scroll)
    scroll.addSubview(stack)
    scroll.translatesAutoresizingMaskIntoConstraints = false
    stack.translatesAutoresizingMaskIntoConstraints = false
    let guide = view.safeAreaLayoutGuide
    let content = scroll.contentLayoutGuide
    NSLayoutConstraint.activate([
      scroll.topAnchor.constraint(equalTo: guide.topAnchor),
      scroll.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
      scroll.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
      stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
      stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
      stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
      stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48)
    ])
    preferredContentSize = CGSize(width: 380, height: 330)
    guard let inbox = try? ShareInbox(), let actor = inbox.currentOwner() else {
      fail(it ? "Apri RIMIAM e accedi, poi riprova." : "Open RIMIAM and sign in, then try again.")
      return
    }
    guard !inbox.hasDraft() else {
      fail(it ? "Prima apri RIMIAM per completare la condivisione precedente." : "Open RIMIAM to finish the previous share first.")
      return
    }
    self.inbox = inbox
    self.actor = actor
  }

  private func fail(_ reason: String? = nil) {
    save.isHidden = true
    message.text = reason ?? (it ? "Scegli testo, un link o fino a 10 file compatibili (8 MiB totali)." : "Choose text, a link or up to 10 supported files (8 MiB total).")
    cancel.setTitle(it ? "Chiudi" : "Close", for: .normal)
  }

  @objc private func dismissRequest() {
    save.isHidden = true
    extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
  }

  @objc private func start() {
    save.isEnabled = false
    save.configuration?.showsActivityIndicator = true
    guard let items = extensionContext?.inputItems as? [NSExtensionItem] else { fail(); return }
    let inputs = items.flatMap { $0.attachments ?? [] }
    guard (1...11).contains(inputs.count) else { fail(); return }
    load(inputs[...])
  }

  private func load(_ inputs: ArraySlice<NSItemProvider>) {
    guard !save.isHidden else { return }
    guard let provider = inputs.first else { finish(); return }
    let rest = inputs.dropFirst()
    let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
    let isFile = types.contains { $0.conforms(to: .fileURL) }
    if !isFile && types.contains(where: { $0.conforms(to: .url) }) {
      provider.loadObject(ofClass: NSURL.self) { object, _ in
        let url = object as? URL
        DispatchQueue.main.async {
          guard let url = url, ["http","https"].contains(url.scheme?.lowercased() ?? "") else { self.fail(); return }
          self.append(url.absoluteString, rest)
        }
      }
      return
    }
    if !isFile && types.contains(where: { $0.conforms(to: .plainText) }) && provider.suggestedName == nil {
      provider.loadObject(ofClass: NSString.self) { object, _ in
        let value = object as? String
        DispatchQueue.main.async {
          guard let value = value else { self.fail(); return }
          self.append(value, rest)
        }
      }
      return
    }
    let allowed = ["jpeg","jpg","png","webp","pdf","txt","md","csv","docx","m4a","mp3","ogg","wav","webm"]
    guard files.count < 10 else { fail(); return }
    let available = remaining
    let suggested = provider.suggestedName
    let type = types.first(where: { allowed.contains($0.preferredFilenameExtension ?? "") })
    if let type = type, let ext = type.preferredFilenameExtension {
      provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
        self.read(url, limit: available, suggested: suggested, ext: ext, rest: rest)
      }
    } else if isFile {
      // Files can vend just the URL. Only accept security-scoped resources
      // explicitly granted by the file provider, never an arbitrary path.
      provider.loadObject(ofClass: NSURL.self) { object, _ in
        guard let url = object as? URL, url.isFileURL,
              allowed.contains(url.pathExtension.lowercased()), url.startAccessingSecurityScopedResource() else {
          DispatchQueue.main.async { self.fail() }
          return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        self.read(url, limit: available, suggested: suggested, ext: url.pathExtension, rest: rest)
      }
    } else {
      fail()
    }
  }

  private func read(_ url: URL?, limit available: Int, suggested: String?, ext: String, rest: ArraySlice<NSItemProvider>) {
      guard let url = url, url.isFileURL,
            let attrs = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
            attrs.isRegularFile == true, attrs.isSymbolicLink != true, let size = attrs.fileSize,
            size > 0, size <= available,
            let handle = try? FileHandle(forReadingFrom: url),
            let data = try? handle.read(upToCount: available+1), data.count == size else {
        DispatchQueue.main.async { self.fail() }
        return
      }
      try? handle.close()
      let filename = suggested ?? url.lastPathComponent
      let name = (filename as NSString).pathExtension.isEmpty ? filename + "." + ext : filename
      DispatchQueue.main.async {
        guard name.utf16.count <= 180 else { self.fail(); return }
        self.files.append(["name":name, "bytes":data])
        self.remaining -= size
        self.load(rest)
      }
  }

  private func append(_ value: String, _ rest: ArraySlice<NSItemProvider>) {
    let next = text.isEmpty ? value : text + "\n" + value
    guard next.utf16.count <= 12000 else { fail(); return }
    text = next
    load(rest)
  }

  private func finish() {
    guard !files.isEmpty || !text.isEmpty, let actor = actor, let inbox = inbox,
          inbox.currentOwner() == actor, !inbox.hasDraft() else { fail(); return }
    do {
      let data = try PropertyListSerialization.data(fromPropertyList: ["owner":actor, "files":files, "text":text] as [String:Any], format: .binary, options: 0)
      try data.write(to: inbox.pending, options: [.atomic, .completeFileProtection])
      extensionContext?.completeRequest(returningItems: nil)
    } catch { fail() }
  }
}
''';
