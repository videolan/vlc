;;;;;;;;;;;;;;;
; 4. Logging  ;
;;;;;;;;;;;;;;;

; Older installers scanned the destination, including the user's skins
; and scripts. Only the files shipped by VLC belong in the new log.
!define VLC_LOG "vlc-uninstall.log"
Var LockedFilesEnd

!macro OpenUninstallLog
  ClearErrors
  FileOpen $UninstallLog "$INSTDIR\${VLC_LOG}" a
  IfErrors 0 +2
    Abort
  FileSeek $UninstallLog 0 END
!macroend

!macro CloseUninstallLog
  FileClose $UninstallLog
  SetFileAttributes "$INSTDIR\${VLC_LOG}" HIDDEN
!macroend

Function RemovePreviousFiles
  ; Check for the ANSI log before opening (and creating) the UTF-16 log.
  ; A 3.x installer can leave both logs after a downgrade.
  StrCpy $R1 ""
  StrCpy $R2 $PreviousVersion 2
  ${IfNot} ${FileExists} "$INSTDIR\${VLC_LOG}"
  ${OrIf} $R2 == "3."
    ${If} ${FileExists} "$INSTDIR\uninstall.log"
      ClearErrors
      FileOpen $R1 "$INSTDIR\uninstall.log" r
      IfErrors 0 +2
        Abort
    ${EndIf}
  ${EndIf}

  ; Keep the log open for writing throughout cleanup and installation.
  !insertmacro OpenUninstallLog
  FileSeek $UninstallLog 0 CUR $R2
  ${If} $R1 == ""
  ${AndIf} $R2 == 0
    Return
  ${EndIf}

  Push "" ; end of the list of files we could not remove
  ${If} $R1 != ""
    Call RemoveLegacyFiles
  ${EndIf}

  FileSeek $UninstallLog 0 SET
  loop:
    ClearErrors
    FileReadUTF16LE $UninstallLog $R0
    IfErrors end
    Push $R0
    Call TrimNewLines
    Pop $R0
    Call RemoveFile
    Goto loop

  end:
  FileSeek $UninstallLog 0 SET
  System::Call 'kernel32::SetEndOfFile(p $UninstallLog) i.r0'
  StrCmp $0 0 0 +2
    Abort
  Delete "$INSTDIR\uninstall.exe"
  Push "\"
  Call RemoveEmptyDirs

  retry:
    Pop $R0
    StrCmp $R0 "" done
    Push $R0
    Call LogFile
    FileSeek $UninstallLog 0 CUR $LockedFilesEnd
    Goto retry
  done:
FunctionEnd

Function RemoveFile
  StrCmp $R0 "" done
  Delete "$INSTDIR\$R0"
  ; Retry locked files on the next upgrade or uninstall.
  IfFileExists "$INSTDIR\$R0" 0 done
    Push $R0
  done:
FunctionEnd

Function RemoveLegacyFiles
  loop:
    ClearErrors
    FileRead $R1 $R0
    IfErrors end
    Push $R0
    Call TrimNewLines
    Pop $R0

    ; Characters lost in ANSI conversion become wildcards for Delete.
    ${StrStr} $R2 $R0 "?"
    StrCmp $R2 "" 0 loop
    ${StrStr} $R2 $R0 "*"
    StrCmp $R2 "" 0 loop

    ; The old installer logged the user's files too. Overwrite the
    ; text files, skins and scripts that we still ship.
    ${StrStr} $R2 $R0 "\"
    ${If} $R2 == ""
      StrCpy $R2 $R0 4 -4
      StrCmp $R2 ".txt" loop
    ${EndIf}
    StrCpy $R2 $R0 6
    StrCmp $R2 "skins\" loop
    StrCpy $R2 $R0 4
    ${If} $R2 == "lua\"
      ; Only remove obsolete Lua 5.1 bytecode (ESC "Lua" 0x51).
      StrCmp $R0 "lua\playlist\appletrailers.luac" checkLua
      StrCmp $R0 "lua\playlist\liveleak.luac" checkLua
      StrCmp $R0 "lua\playlist\youtube.luac" checkLua
      StrCmp $R0 "lua\sd\icecast.luac" 0 loop
      checkLua:
      ClearErrors
      FileOpen $R2 "$INSTDIR\$R0" r
      IfErrors loop
      FileRead $R2 $R3 5
      FileClose $R2
      StrCmpS $R3 "${U+001B}LuaQ" 0 loop
    ${EndIf}

    Call RemoveFile
    Goto loop
  end:
  FileClose $R1
  Delete "$INSTDIR\uninstall.log"
FunctionEnd

;;;;;;;;;;;;;;;;;;;;
; 5. Installations ;
;;;;;;;;;;;;;;;;;;;;

Function LogFile
  Pop $R0
  ; The log starts with the files we could not delete. SetOverwrite
  ; ifdiff may have kept one of them, so avoid logging it twice.
  ${If} $LockedFilesEnd > 0
    FileSeek $UninstallLog 0 SET
    ${Do}
      ClearErrors
      FileReadUTF16LE $UninstallLog $R1
      IfErrors append
      StrCmp $R1 "$R0$\r$\n" alreadyLogged
      FileSeek $UninstallLog 0 CUR $R2
    ${LoopUntil} $R2 >= $LockedFilesEnd
    append:
    FileSeek $UninstallLog 0 END
  ${EndIf}

  FileWriteUTF16LE $UninstallLog "$R0$\r$\n"
  Return

  alreadyLogged:
  FileSeek $UninstallLog 0 END
FunctionEnd

!macro InstallFile PATH
  File "${PATH}"
  Push "${PATH}"
  Call LogFile
!macroend

; Expand each pattern at build time. Log each file immediately, even
; when SetOverwrite ifdiff kept an identical copy from the last install.
!macro InstallFiles PATTERN MODE
  !tempfile FILES
  !system 'python3 helpers/install.py "${PATTERN}" "${FILES}" ${MODE}' = 0
  !include /CHARSET=UTF8 "${FILES}"
  !delfile "${FILES}"
  !undef FILES
!macroend
