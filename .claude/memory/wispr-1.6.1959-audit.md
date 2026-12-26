# Wispr Flow 1.6.1959 Status scan

Both 1.6.1948 and 1.6.1959 pass all 76 pristine tripwires.

- The Status collector still checks Windows or Linux in all three visual
  surface paths. The Status preload and Hub renderer platform counts are
  unchanged. The main bundle still has 79 Linux literals and the existing
  Linux platform checks pass.
- In 1.6.1959 the initial scan registers for viewport changes before the
  effect returns its cleanup function. Cleanup removes the same scan.
  Queue the initial report after registration so an empty window still
  reports once. Reject mismatched registration and cleanup.
- The hot area and remeasure event literals are unchanged. The regression
  was in the order of operations after the listener, so the fixture checks
  the callback pairing and exercises reporting with an empty DOM.
