import { Ionicons } from "@expo/vector-icons";
import * as WebBrowser from "expo-web-browser";
import { router, useLocalSearchParams } from "expo-router";
import { useCallback, useEffect, useMemo, useState } from "react";
import { ActivityIndicator, Platform, Pressable, ScrollView, View } from "react-native";
import Animated, { FadeInDown } from "react-native-reanimated";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { WebView, type WebViewMessageEvent } from "react-native-webview";
import { AppText } from "@/components/AppText";
import { Button } from "@/components/Button";
import { Banner } from "@/components/Misc";
import { WebAppFrame } from "@/components/WebAppFrame";
import { JobProgress } from "@/components/workspace/JobProgress";
import { shareFile } from "@/lib/exporter";
import { feedback } from "@/lib/feedback";
import { getAppHtml, getCachedProject, startAppBuild } from "@/lib/projects";
import { useJobPoll } from "@/lib/useJobPoll";
import { APP_ERROR_MESSAGE_TYPE, prepareAppPreview } from "@/shared/appRuntime";
import { withAudioBoost } from "@/shared/audioBoost";
import { useTheme } from "@/theme";

const MAX_REPORTED_ERRORS = 6;
const FIX_STEPS = ["Finding what went wrong…", "Fixing it…", "Double-checking everything…", "Almost there…"];

/**
 * Plays a built app. The generated app runs in its own sandboxed web view:
 * it has no bridge to BuildBrief's code, session or storage, and links that
 * try to leave the app open in the browser instead. The only thing it can
 * send back is an error message, which powers "Fix it for me".
 */
export default function Preview() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { colors, radius } = useTheme();
  const insets = useSafeAreaInsets();
  const [source, setSource] = useState<string | null | undefined>(undefined);
  const [name, setName] = useState("Your app");
  const [reloadKey, setReloadKey] = useState(0);
  const [appErrors, setAppErrors] = useState<string[]>([]);
  const [message, setMessage] = useState<{ tone: "danger" | "warning" | "success"; text: string } | null>(null);
  const [startingFix, setStartingFix] = useState(false);
  const fixJob = useJobPoll(id, "app");
  const fixing = fixJob.phase === "running";

  const html = useMemo(() => (source ? prepareAppPreview(source) : source), [source]);

  useEffect(() => {
    getCachedProject(id).then((p) => p && setName(p.name));
    getAppHtml(id).then(setSource);
  }, [id]);

  function restart() {
    setAppErrors([]);
    setReloadKey((k) => k + 1);
  }

  const addAppError = useCallback((message: string) => {
    const text = message.trim().slice(0, 500);
    if (!text) return;
    setAppErrors((list) => (list.includes(text) || list.length >= MAX_REPORTED_ERRORS ? list : [...list, text]));
  }, []);

  function onMessage(event: WebViewMessageEvent) {
    try {
      const data = JSON.parse(event.nativeEvent.data) as { type?: unknown; message?: unknown };
      if (data?.type !== APP_ERROR_MESSAGE_TYPE || typeof data.message !== "string") return;
      addAppError(data.message);
    } catch {
      // Not one of ours: ignore.
    }
  }

  async function fix() {
    setStartingFix(true);
    setMessage(null);
    feedback.start();
    try {
      await startAppBuild(id, { fixErrors: appErrors });
      fixJob.start({
        onDone: async (unfinished) => {
          const fresh = await getAppHtml(id);
          if (fresh) setSource(fresh);
          restart();
          if (unfinished) {
            feedback.error();
            setMessage({ tone: "warning", text: unfinished });
          } else {
            feedback.success();
            setMessage({ tone: "success", text: "All fixed. Give it another go!" });
          }
        },
        onFailed: (text) => {
          feedback.error();
          setMessage({ tone: "danger", text });
        },
      });
    } catch (e) {
      feedback.error();
      setMessage({ tone: "danger", text: e instanceof Error ? e.message : "Couldn't start the fix. Please try again." });
    } finally {
      setStartingFix(false);
    }
  }

  const iconButton = (icon: keyof typeof Ionicons.glyphMap, label: string, onPress: () => void) => (
    <Pressable onPress={() => { feedback.tap(); onPress(); }} hitSlop={10} accessibilityRole="button" accessibilityLabel={label} style={{ padding: 6 }}>
      <Ionicons name={icon} size={24} color={colors.text} />
    </Pressable>
  );

  return (
    <View style={{ flex: 1, backgroundColor: colors.background, paddingTop: insets.top }}>
      <View style={{ flexDirection: "row", alignItems: "center", paddingHorizontal: 12, paddingVertical: 8, gap: 6, borderBottomWidth: 1, borderBottomColor: colors.border }}>
        {iconButton("close", "Close", () => router.back())}
        <AppText variant="subheading" style={{ flex: 1 }} numberOfLines={1} align="center">{name}</AppText>
        {iconButton("refresh", "Restart app", restart)}
        {iconButton("share-outline", "Share app file", async () => {
          if (!source) return;
          const file = (name.toLowerCase().replace(/[^a-z0-9]+/g, "-") || "app") + ".html";
          await shareFile(file, withAudioBoost(source), "text/html", "public.html");
        })}
      </View>

      {fixing ? (
        <ScrollView contentContainerStyle={{ padding: 20, paddingBottom: insets.bottom + 20 }}>
          <JobProgress title="Fixing your app" steps={FIX_STEPS} startedAt={fixJob.startedAt} typicalSeconds={45} />
        </ScrollView>
      ) : html === undefined ? (
        <View style={{ flex: 1, alignItems: "center", justifyContent: "center", gap: 12 }}>
          <ActivityIndicator color={colors.accent} />
          <AppText color="muted">Opening your app…</AppText>
        </View>
      ) : html === null ? (
        <View style={{ padding: 20 }}>
          <Banner tone="danger" icon="alert-circle" text="This app isn't available yet. Build it from the project's Build App tab." />
        </View>
      ) : (
        <>
          {message ? (
            <Pressable onPress={() => setMessage(null)} accessibilityHint="Dismisses this message" style={{ paddingHorizontal: 12, paddingTop: 10 }}>
              <Banner tone={message.tone} icon={message.tone === "success" ? "checkmark-circle" : "information-circle"} text={message.text} />
            </Pressable>
          ) : null}
          {appErrors.length > 0 ? (
            <Animated.View
              entering={FadeInDown.duration(220)}
              style={{ margin: 12, marginBottom: 0, padding: 12, gap: 10, borderRadius: radius.md, backgroundColor: colors.accentSoft, borderWidth: 1, borderColor: colors.accent + "44" }}
            >
              <View style={{ flexDirection: "row", gap: 10, alignItems: "flex-start" }}>
                <Ionicons name="construct" size={18} color={colors.accent} style={{ marginTop: 1 }} />
                <View style={{ flex: 1, gap: 2 }}>
                  <AppText variant="bodyStrong">Something in this app isn&apos;t working right.</AppText>
                  <AppText variant="caption" color="muted">BuildBrief can fix it for you in about a minute.</AppText>
                </View>
              </View>
              <Button title="Fix it for me" icon="sparkles" size="sm" fullWidth loading={startingFix} onPress={fix} withFeedback={false} />
            </Animated.View>
          ) : null}
          {Platform.OS === "web" ? (
            <WebAppFrame
              key={reloadKey}
              html={html}
              title={`${name} app`}
              onAppError={addAppError}
              marginTop={appErrors.length || message ? 12 : 0}
            />
          ) : (
            <WebView
              key={reloadKey}
              source={{ html }}
              originWhitelist={["about:*", "data:*"]}
              onMessage={onMessage}
              onShouldStartLoadWithRequest={(req) => {
                if (req.url.startsWith("about:") || req.url.startsWith("data:")) return true;
                if (/^https?:/i.test(req.url)) void WebBrowser.openBrowserAsync(req.url);
                return false;
              }}
              javaScriptEnabled
              domStorageEnabled
              allowsInlineMediaPlayback
              mediaPlaybackRequiresUserAction={false}
              setSupportMultipleWindows={false}
              allowFileAccess={false}
              style={{ flex: 1, backgroundColor: "#fff" }}
              containerStyle={{ paddingBottom: insets.bottom, marginTop: appErrors.length || message ? 12 : 0 }}
            />
          )}
        </>
      )}
    </View>
  );
}
