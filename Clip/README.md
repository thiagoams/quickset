# QuickSet Clip — Round 1 (Simulator)

Código Swift do App Clip demo. **Não foi compilado** (sem Xcode aqui) — espera 1-2 ajustes pequenos (nome de cor/fonte).

## 1. Criar o target (pelo Xcode, não edita o pbxproj na mão)
1. File > New > Target > iOS > **App Clip**
2. Product Name: `QuickSet Clip` · Embed in: **QuickSet** · desmarca "Include Tests"
3. Bundle ID fica `<bundle do app>.Clip` (Xcode preenche). Confirma se o app é mesmo `com.thiagoaugusto.gymset` — o último que eu vi era `app.quickset.new.91009669-…`.
4. Xcode cria o scheme `QuickSet Clip`, a fase "Embed App Clips" no QuickSet e as entitlements dos dois lados.
5. Apaga o `ContentView.swift`/`QuickSet_ClipApp.swift` do template e arrasta esta pasta `Clip/` (target: só QuickSet Clip).

## 2. Target Membership
**Marcar também no QuickSet Clip:**
- `Models.swift`
- `RestTimerManager.swift`
- `Color+Brand.swift` (+ o arquivo onde estiverem `qsFont` / `qsNumberFont`, se for outro)
- Se o `qsFont` usa fonte custom: o arquivo da fonte + `UIAppFonts` no Info.plist do Clip

**NÃO marcar:** `CharacterCard.swift`, `WorkoutCelebration.swift`, `WorkoutSessionView.swift`, `AppPreferences.swift` (o `ClipPreferenceShim.swift` substitui; se marcar o AppPreferences, apaga o shim).

## 3. Assets
- GIFs (resource no bundle, membership do Clip): `CharacterHome.gif`, `CharacterResting1.gif`, `CharacterRest.gif`. Opcionais: `CharacterRest2/3.gif`, `CharacterCelebrate.gif` — o código só usa os que existirem.
- Asset catalog do Clip: `SessionRingBackground`, `HomeSpeechTail`, AppIcon.
- Outras cenas (`WorkoutSceneThailand`…): adiciona no catalog e em `ClipCharacterArt.scenes`.

## 4. Info.plist (Clip)
```xml
<key>CFBundleDisplayName</key><string>QuickSet Try</string>
<key>NSAppClip</key>
<dict>
  <key>NSAppClipRequestEphemeralUserNotification</key><false/>
  <key>NSAppClipRequestLocationConfirmation</key><false/>
</dict>
```

## 5. Entitlements (Xcode gera, só confere)
Clip:
```xml
<key>com.apple.developer.parent-application-identifiers</key>
<array><string>$(AppIdentifierPrefix)com.thiagoaugusto.gymset</string></array>
```
App principal: `com.apple.developer.associated-appclip-app-identifiers` → `$(AppIdentifierPrefix)com.thiagoaugusto.gymset.Clip`
Sem HealthKit, iCloud, App Groups, MusicKit no Clip.

## 6. Checklist
- [ ] Scheme `QuickSet Clip` roda no Simulator
- [ ] Scheme `QuickSet` continua verde
- [ ] Demo: Log Set → descanso → personagem → FINISH IT → comemoração → Share → Get QuickSet
- [ ] Nenhum prompt de Health / Music / Local Network / Notificações
- [ ] Tamanho: Archive > Export com App Thinning → `App Thinning Size Report.txt`. Mira ≤ 15 MB (limite pra NFC/QR do Round 2). Se passar, deixa só CharacterHome + 1 pose de rest.

> `Get QuickSet` usa `appStoreOverlay` (SKOverlay). No Simulator, sem o app no App Store Connect, pode não aparecer nada — normal.

## Arquivos
| Arquivo | O que faz |
|---|---|
| `ClipApp.swift` | @main, desliga notificações de rest, root session → finish |
| `ClipDemoRoutine.swift` | Bench / OHP / Lateral Raise, 2 séries cada |
| `ClipSessionStore.swift` | Contador de séries só em memória |
| `ClipSessionView.swift` | Pager, reps/kg, Log Set, dock de descanso, FINISH IT |
| `ClipCharacter.swift` | Player de GIF, balão, poses, cena + barra de HP |
| `ClipFinishView.swift` | Comemoração, recibo, share card, Get QuickSet |
| `ClipPreferenceShim.swift` | `AppPreferenceKey` pro RestTimerManager compartilhado |
