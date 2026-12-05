import { createElement, useEffect, useRef } from "react";
import { View } from "react-native";
import { APP_ERROR_MESSAGE_TYPE } from "@/shared/appRuntime";

// The web preview of the phone app has no native web view, so built apps
// play in a sandboxed iframe instead, the same way the website plays them:
// scripts run, but the app can't reach BuildBrief's page, storage or session.
// Phones keep using react-native-webview.
const SANDBOX = "allow-scripts allow-forms allow-modals allow-pointer-lock";

export function WebAppFrame({
  html,
  title,
  onAppError,
  marginTop,
}: {
  html: string;
  title: string;
  onAppError: (message: string) => void;
  marginTop: number;
}) {
  const frame = useRef<HTMLIFrameElement | null>(null);

  useEffect(() => {
    function onMessage(event: MessageEvent) {
      if (event.source !== frame.current?.contentWindow) return;
      const data = event.data as { type?: unknown; message?: unknown } | null;
      if (data?.type === APP_ERROR_MESSAGE_TYPE && typeof data.message === "string") onAppError(data.message);
    }
    window.addEventListener("message", onMessage);
    return () => window.removeEventListener("message", onMessage);
  }, [onAppError]);

  return (
    <View style={{ flex: 1, marginTop, backgroundColor: "#fff" }}>
      {createElement("iframe", {
        ref: frame,
        title,
        srcDoc: html,
        sandbox: SANDBOX,
        allow: "autoplay; fullscreen",
        style: { border: 0, width: "100%", height: "100%", display: "block", background: "#fff" },
      })}
    </View>
  );
}
