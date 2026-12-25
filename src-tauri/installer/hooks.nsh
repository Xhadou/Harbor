; What the Windows installer does beyond Tauri's template (tauri-bundler, installer.nsi).
;
; Another Harbor may be installed: the folder and uninstall entry "Harbor", harbor.exe,
; "Harbor.lnk" and the file type HarborVideo are its. The template names all of ours after
; productName and mainBinaryName (tauri.windows.conf.json), so it stays away from those by
; itself. Everything here is removed only where it still points at this installation.
;
; The keys under HARBOR_LINKS are written by src-tauri/src/windows_shell/links.rs.

!define HARBOR_LINKS "Software\Harbor for Windows\Links"
!define HARBOR_VIDEO "HarborForWindows.Video"
!define HARBOR_START_MENU "$SMPROGRAMS\Harbor for Windows"

; The template would make Harbor the default for these. An entry under OpenWithProgids only
; offers it.
!macro HARBOR_OFFER_VIDEO EXT
  WriteRegStr SHCTX "Software\Classes\.${EXT}\OpenWithProgids" "${HARBOR_VIDEO}" ""
!macroend

!macro HARBOR_WITHDRAW_VIDEO EXT
  DeleteRegValue SHCTX "Software\Classes\.${EXT}\OpenWithProgids" "${HARBOR_VIDEO}"
  DeleteRegKey /ifempty SHCTX "Software\Classes\.${EXT}\OpenWithProgids"
  DeleteRegKey /ifempty SHCTX "Software\Classes\.${EXT}"
!macroend

!macro HARBOR_EACH_VIDEO DO
  !insertmacro ${DO} "mkv"
  !insertmacro ${DO} "mp4"
  !insertmacro ${DO} "avi"
  !insertmacro ${DO} "mov"
  !insertmacro ${DO} "webm"
  !insertmacro ${DO} "m4v"
!macroend

; Links Harbor opens go back to the program that had them before it, or to none.
!macro HARBOR_GIVE_BACK SCHEME
  ReadRegStr $R7 HKCU "Software\Classes\${SCHEME}\shell\open\command" ""
  ${If} $R7 == "$\"$INSTDIR\${MAINBINARYNAME}.exe$\" $\"%1$\""
    DeleteRegKey HKCU "Software\Classes\${SCHEME}"
    ReadRegStr $R7 HKCU "${HARBOR_LINKS}\${SCHEME}\shell\open\command" ""
    ${If} $R7 != ""
      System::Call 'advapi32::RegCreateKeyW(p 0x80000001, w "Software\Classes\${SCHEME}", *p .r1) i .r0'
      ${If} $0 = 0
        System::Call 'advapi32::RegCopyTreeW(p 0x80000001, w "${HARBOR_LINKS}\${SCHEME}", p r1) i .r0'
        System::Call 'advapi32::RegCloseKey(p r1)'
      ${EndIf}
    ${EndIf}
  ${EndIf}
  DeleteRegKey HKCU "${HARBOR_LINKS}\${SCHEME}"
!macroend

!macro NSIS_HOOK_POSTINSTALL
  WriteRegStr SHCTX "Software\Classes\${HARBOR_VIDEO}" "" "Video file"
  WriteRegStr SHCTX "Software\Classes\${HARBOR_VIDEO}\DefaultIcon" "" "$INSTDIR\${MAINBINARYNAME}.exe,0"
  WriteRegStr SHCTX "Software\Classes\${HARBOR_VIDEO}\shell\open\command" "" "$\"$INSTDIR\${MAINBINARYNAME}.exe$\" $\"%1$\""
  !insertmacro HARBOR_EACH_VIDEO HARBOR_OFFER_VIDEO
  !insertmacro UPDATEFILEASSOC

  ; The Start menu says "Harbor". The other Harbor's entry has that name in the folder above,
  ; so ours sits in a folder of its own.
  ${If} ${FileExists} "$SMPROGRAMS\${PRODUCTNAME}.lnk"
    CreateDirectory "${HARBOR_START_MENU}"
    Delete "${HARBOR_START_MENU}\Harbor.lnk"
    Rename "$SMPROGRAMS\${PRODUCTNAME}.lnk" "${HARBOR_START_MENU}\Harbor.lnk"
  ${EndIf}
!macroend

!macro NSIS_HOOK_POSTUNINSTALL
  ${If} $UpdateMode <> 1
    !insertmacro HARBOR_GIVE_BACK "harbor"
    !insertmacro HARBOR_GIVE_BACK "stremio"

    ReadRegStr $R7 SHCTX "Software\Classes\${HARBOR_VIDEO}\shell\open\command" ""
    ${If} $R7 == "$\"$INSTDIR\${MAINBINARYNAME}.exe$\" $\"%1$\""
      !insertmacro HARBOR_EACH_VIDEO HARBOR_WITHDRAW_VIDEO
      DeleteRegKey SHCTX "Software\Classes\${HARBOR_VIDEO}"
    ${EndIf}
    !insertmacro UPDATEFILEASSOC

    !insertmacro IsShortcutTarget "${HARBOR_START_MENU}\Harbor.lnk" "$INSTDIR\${MAINBINARYNAME}.exe"
    Pop $0
    ${If} $0 = 1
      !insertmacro UnpinShortcut "${HARBOR_START_MENU}\Harbor.lnk"
      Delete "${HARBOR_START_MENU}\Harbor.lnk"
      RMDir "${HARBOR_START_MENU}"
    ${EndIf}

    ; Files Harbor needs only while it runs (windows_shell/own_temp.rs).
    RMDir /r "$TEMP\Harbor for Windows"

    ; What the person chose for links stays with the rest of their data unless that goes too.
    ${If} $DeleteAppDataCheckboxState = 1
      DeleteRegKey HKCU "${HARBOR_LINKS}"
      DeleteRegKey /ifempty HKCU "${MANUKEY}"
    ${EndIf}
  ${EndIf}
!macroend
