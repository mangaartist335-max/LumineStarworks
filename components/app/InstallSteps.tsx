/** How to install BuildBrief by hand, for browsers without an install prompt. */
export function InstallSteps() {
  return (
    <div className="space-y-4 text-sm">
      <div>
        <p className="font-medium">iPhone or iPad (Safari)</p>
        <p className="mt-1 text-muted">
          Tap the <span className="font-medium text-foreground">Share</span> button, then{" "}
          <span className="font-medium text-foreground">Add to Home Screen</span>.
        </p>
      </div>
      <div>
        <p className="font-medium">Android (Chrome)</p>
        <p className="mt-1 text-muted">
          Tap the <span className="font-medium text-foreground">⋮</span> menu, then{" "}
          <span className="font-medium text-foreground">Install app</span> or{" "}
          <span className="font-medium text-foreground">Add to Home screen</span>.
        </p>
      </div>
      <div>
        <p className="font-medium">Computer (Chrome or Edge)</p>
        <p className="mt-1 text-muted">
          Click the install icon at the right end of the address bar, or open the browser
          menu and choose <span className="font-medium text-foreground">Install BuildBrief</span>.
        </p>
      </div>
    </div>
  );
}
