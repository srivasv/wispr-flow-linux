# Wispr 1.6.1869 foreground context and status reports

Compared with 1.6.1850, the new bundle has five more direct Linux checks.

- Two update foreground app context, two gate conference detection and
  select the Linux identifier, and one logs the foreground read state.
  Use lastAppFrontRead to distinguish 48 reads from the proxy build’s 43.
- The helper logs an error once and warns on subsequent missing-script
  checks. Both branches carry the same message. The packaged path still
  resolves through the existing Linux helper patch.
- On Linux the status handler can clear rectangles with an empty array
  after validation and before forwarding the same report’s shapeRects.
  Keep the report identity check across that call.
- The direct Windows and Darwin equality counts remain 65 and 52. Hub
  still has 14 Linux CSS selectors. All ten platform-aware renderers
  still expose distinct Windows and Linux flags.
