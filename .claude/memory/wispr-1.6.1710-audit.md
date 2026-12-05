# Wispr 1.6.1710 status-window report

The Windows-gated status-window rectangle handler gained a third argument
by 1.6.1689. On 1.6.1710 the shape manager records it as `pulseInFlight`
in viewport-mismatch diagnostics. Sender validation, the viewport tolerance,
the 128-rectangle cap and the caller's rejected-report fallback still apply.
Preserve the expression when widening the two Windows guards for X11.
The change is in Electron's main bundle and uses no helper IPC.
