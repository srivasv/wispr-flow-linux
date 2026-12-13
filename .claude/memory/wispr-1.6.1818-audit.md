# Wispr 1.6.1818 status input and platform checks

The Hyprland input proxy changes two status window paths from 1.6.1785.

- Both DidHide senders call a provider that returns screen coordinates. It
  adds the content origin to a proxy pointer or falls back to Electron.
  Keep the provider call and subtract the window origin once on Wayland.
- Windows and Linux still attach the shape manager. A second, conditional
  call attaches the proxy to the same window. The Linux report and native
  shape application paths remain in place.

The two additional direct Linux checks (41 to 43) select Unix lock paths
and acquisition. The proxy feature flag distinguishes the new bundle for
the exact count check. Hub still has 14 Linux CSS selectors and Status
still reads screenX 12 times. Neither change requires helper IPC changes.
