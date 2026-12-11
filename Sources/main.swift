// AirMeet — silencia/activa Google Meet (en Chrome) pulsando el tallo de los AirPods
// (o la Digital Crown de los AirPods Max).
// Requiere macOS 14+. Compilar con: bash build.sh
//
// Cómo funciona:
//  1. Abre el micrófono con AVAudioEngine (descarta el audio) para que macOS
//     le envíe el gesto de mute de los AirPods (AVAudioApplication, macOS 14+).
//  2. En cada pulsación, con AppleScript busca la pestaña de Meet en Chrome,
//     la trae al frente y envía Cmd+D (atajo de Meet), así el botón de Meet
//     queda sincronizado.
//  3. Devuelve el foco a la app que tenías delante.

import AppKit
import ApplicationServices
import AVFAudio
import AVFoundation

setvbuf(stdout, nil, _IOLBF, 0)

let bundleID = "com.local.airmeet"
let chromeID = "com.google.Chrome"
let engineFirst = CommandLine.arguments.contains("--engine-first")

// MARK: - Log (consola + ~/Library/Logs/AirMeet.log)

let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/AirMeet.log")
let stamp = ISO8601DateFormatter()

/// Llamar siempre desde el hilo principal.
func log(_ msg: String) {
    let line = "\(stamp.string(from: Date())) \(msg)\n"
    print(line, terminator: "")
    guard let data = line.data(using: .utf8) else { return }
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile()
        h.write(data)
        try? h.close()
    } else {
        try? data.write(to: logURL)
    }
}

// MARK: - Una sola instancia

let myPID = ProcessInfo.processInfo.processIdentifier
if let other = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .first(where: { $0.processIdentifier != myPID }) {
    log("Ya hay un AirMeet corriendo (pid \(other.processIdentifier)). Salgo.")
    exit(0)
}

// MARK: - AppleScript

let meetSource = """
if application id "com.google.Chrome" is not running then return "chrome-cerrado"
tell application id "com.google.Chrome"
    repeat with w in windows
        set i to 0
        repeat with t in tabs of w
            set i to i + 1
            set u to URL of t
            if (u contains "meet.google.com/") and (u does not contain "meet.google.com/landing") then
                set active tab index of w to i
                set index of w to 1
                activate
                delay 0.2
                tell application "System Events" to keystroke "d" using command down
                delay 0.1
                return "ok"
            end if
        end repeat
    end repeat
end tell
return "sin-pestana-meet"
"""

let meetScript: NSAppleScript? = {
    guard let s = NSAppleScript(source: meetSource) else { return nil }
    var err: NSDictionary?
    if !s.compileAndReturnError(&err) {
        // Puede fallar si Chrome no está instalado; se reintenta al ejecutar.
        if let err { print("Aviso compilando AppleScript: \(err)") }
    }
    return s
}()

@discardableResult
func runAppleScript(_ script: NSAppleScript) -> String? {
    var err: NSDictionary?
    let result = script.executeAndReturnError(&err)
    if let err {
        let num = err[NSAppleScript.errorNumber] as? Int ?? 0
        let msg = err[NSAppleScript.errorMessage] as? String ?? "\(err)"
        var hint = ""
        if num == -1743 { hint = " → Falta permiso de Automatización (Ajustes > Privacidad y seguridad > Automatización > AirMeet)." }
        if num == 1002 || msg.contains("1002") { hint = " → Falta permiso de Accesibilidad (Ajustes > Privacidad y seguridad > Accesibilidad > AirMeet)." }
        log("Error AppleScript \(num): \(msg)\(hint)")
        return nil
    }
    return result.stringValue
}

/// Vuelve a poner delante la app que estaba antes. Se hace vía System Events
/// porque en macOS 14 una app en segundo plano no puede activar a otra directamente.
func restoreFocus(_ app: NSRunningApplication?) {
    guard let app, let id = app.bundleIdentifier, id != chromeID,
          !id.contains("\"") else { return }
    let src = "tell application \"System Events\" to set frontmost of (first process whose bundle identifier is \"\(id)\") to true"
    if let s = NSAppleScript(source: src) { runAppleScript(s) }
}

var busy = false

func toggleMeet() {
    guard !busy else { log("Pulsación ignorada (todavía procesando la anterior)."); return }
    guard let meetScript else { log("No se pudo crear el AppleScript."); return }
    busy = true
    defer { busy = false }

    let previous = NSWorkspace.shared.frontmostApplication
    let result = runAppleScript(meetScript)
    switch result {
    case "ok":
        log("Cmd+D enviado a Meet.")
        restoreFocus(previous)
    case "chrome-cerrado":
        log("Chrome no está abierto.")
    case "sin-pestana-meet":
        log("No encontré ninguna pestaña de meet.google.com en Chrome.")
    default:
        break
    }
}

// MARK: - Permisos

func checkAccessibility() {
    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    if AXIsProcessTrustedWithOptions([key: true] as CFDictionary) {
        log("Accesibilidad: OK.")
    } else {
        log("Accesibilidad: FALTA. Activá AirMeet en Ajustes > Privacidad y seguridad > Accesibilidad (sin esto no se puede enviar Cmd+D).")
    }
}

func withMicAccess(_ then: @escaping () -> Void) {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
        log("Micrófono: OK.")
        then()
    case .notDetermined:
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async {
                if granted { log("Micrófono: concedido."); then() }
                else { log("Micrófono: denegado. Salgo."); exit(1) }
            }
        }
    default:
        log("Micrófono: denegado. Activalo en Ajustes > Privacidad y seguridad > Micrófono > AirMeet. Salgo.")
        exit(1)
    }
}

// MARK: - Micrófono + gesto de los AirPods

let engine = AVAudioEngine()
var tapInstalled = false

func startEngine() {
    let input = engine.inputNode
    if tapInstalled {
        input.removeTap(onBus: 0)
        tapInstalled = false
    }
    let fmt = input.inputFormat(forBus: 0)
    guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
        log("No hay micrófono disponible. Espero a que cambie la configuración de audio.")
        return
    }
    // Tap que descarta los datos: solo hace falta que el micro esté abierto.
    input.installTap(onBus: 0, bufferSize: 1024, format: nil) { _, _ in }
    tapInstalled = true
    do {
        try engine.start()
        log("Micrófono abierto (\(Int(fmt.sampleRate)) Hz, \(fmt.channelCount) canal/es).")
    } catch {
        log("Error abriendo el micrófono: \(error)")
    }
}

func registerMuteHandler() {
    do {
        try AVAudioApplication.shared.setInputMuteStateChangeHandler { muted in
            DispatchQueue.main.async {
                log("Pulsación del tallo (estado del sistema: \(muted ? "mute" : "unmute")).")
                toggleMeet()
            }
            return true
        }
        log("Handler del gesto registrado.")
    } catch {
        log("Error registrando el handler del gesto: \(error). Salgo.")
        exit(1)
    }
}

// Si conectás/desconectás los AirPods cambia el dispositivo de entrada: reabrir el micro.
NotificationCenter.default.addObserver(
    forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
) { _ in
    log("Cambió la configuración de audio. Reabro el micrófono.")
    engine.stop()
    startEngine()
}

// MARK: - Arranque

let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // sin icono en el Dock (además de LSUIElement)

log("AirMeet arrancando — \(ProcessInfo.processInfo.operatingSystemVersionString)\(engineFirst ? " [--engine-first]" : "")")
checkAccessibility()
withMicAccess {
    if engineFirst {
        startEngine()
        registerMuteHandler()
    } else {
        registerMuteHandler()
        startEngine()
    }
    log("Listo. Pulsá el tallo de los AirPods para silenciar/activar Meet.")
}
app.run()
