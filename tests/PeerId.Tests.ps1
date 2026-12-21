# A session's peer ID, as Claude Code's own peer list shows it, and p, which copies it.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  $script:Sock = '\\.\pipe\LOCAL\cc-msg-00000000000000000000000000000000'
  function Row([hashtable]$over = @{}) {
    $r = @{ NAME = 'footest'; TITLE = 'footest'; STATE = 'idle'; KIND = 'interactive'; CWD = '-'; _SessionId = 's1'; _Transcript = '-'
            _Parent = $null; _Job = $null; _Agent = ''; _Gone = $null
            _Src = [pscustomobject]@{ name = 'footest'; pid = 27556; messagingSocketPath = $script:Sock } }
    foreach ($k in $over.Keys) { $r[$k] = $over[$k] }
    [pscustomobject]$r
  }
}

Describe 'Get-PeerId' {
  # the wanted IDs were computed outside ctop, by Python's hashlib
  It 'is the first 6 hex digits of the SHA-256 of "session:" and the path (<Path>)' -ForEach @(
    @{ Path = '\\.\pipe\LOCAL\cc-msg-00000000000000000000000000000000'; Want = 'ef3ec9' }
    @{ Path = '/tmp/cc-socks/1234.sock'; Want = 'cff887' }
  ) { Get-PeerId ([pscustomobject]@{ messagingSocketPath = $Path }) | Should -BeExactly $Want }
  It 'is empty for a session with no path' {
    Get-PeerId ([pscustomobject]@{ pid = 27556 }) | Should -Be ''
    Get-NameTail (Row @{ _Src = [pscustomobject]@{ name = 'footest'; pid = 27556 } }) | Should -Be '' -Because 'a PID there would read as a peer ID'
  }
  It 'does not change with the name, the session id or the PID' {
    $a = Get-RowPeerId (Row); $b = Get-RowPeerId (Row @{ NAME = 'x'; _SessionId = 's2'; _Src = [pscustomobject]@{ name = 'x'; pid = 1; messagingSocketPath = $script:Sock } })
    $b | Should -BeExactly $a
  }
}

Describe 'the contact and the peer ID' {
  It 'gives the ID, and says to message the peer marked with it' {
    $t = Format-Contact (Row) 'box'
    $t | Should -Match '(?m)^Peer ID: +ef3ec9 '
    $t | Should -Match 'message the one marked \[ef3ec9\]'
  }
  It 'falls back to the registry file for a session with none' {
    $t = Format-Contact (Row @{ _Src = [pscustomobject]@{ name = 'footest'; pid = 27556 } }) 'box'
    $t | Should -Not -Match 'Peer ID'
    $t | Should -Match 'to read its current name in \S+27556\.json'
  }
}

Describe 'p' {
  BeforeEach { Mock Copy-Text { }; $script:Flash = '' }
  It 'copies the bare peer ID' {
    Copy-From 'p' @{ PeerId = '9ace4c' }
    Should -Invoke Copy-Text -Times 1 -Exactly -ParameterFilter { $text -ceq '9ace4c' }
  }
  It 'says why when the row has none, and copies nothing' {
    Copy-From 'p' @{ PeerId = '' }
    Should -Invoke Copy-Text -Times 0
    $script:Flash | Should -Match '^no peer ID'
  }
}
