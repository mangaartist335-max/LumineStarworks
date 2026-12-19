import { Link, router } from "expo-router";
import { useState } from "react";
import { Ionicons } from "@expo/vector-icons";
import { Pressable, View } from "react-native";
import { AppText } from "@/components/AppText";
import { Wordmark } from "@/components/Brand";
import { Button } from "@/components/Button";
import { Banner } from "@/components/Misc";
import { Screen } from "@/components/Screen";
import { TextField } from "@/components/TextField";
import { friendlyAuthError } from "@/lib/auth";
import { API_BASE_URL, MINIMUM_AGE, TERMS_VERSION } from "@/lib/config";
import { feedback } from "@/lib/feedback";
import { supabase } from "@/lib/supabase";
import * as WebBrowser from "expo-web-browser";
import { useTheme } from "@/theme";

export default function SignUp() {
  const { colors } = useTheme();
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [agreed, setAgreed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [info, setInfo] = useState<string | null>(null);

  async function submit() {
    setError(null);
    setInfo(null);
    if (!email.trim() || !password) return setError("Enter your email and a password.");
    if (password.length < 8) return setError("Use at least 8 characters for your password.");
    if (!agreed) return setError(`Please confirm you're ${MINIMUM_AGE} or older and agree to the Terms and Privacy Policy.`);
    setBusy(true);
    const { data, error: err } = await supabase.auth.signUp({
      email: email.trim(),
      password,
      options: {
        data: {
          display_name: name.trim() || email.trim().split("@")[0],
          // A record of what the person agreed to, and when.
          terms_version: TERMS_VERSION,
          terms_accepted_at: new Date().toISOString(),
          age_confirmed: MINIMUM_AGE,
        },
        // Email confirmation links open the website, which signs the user in.
        emailRedirectTo: `${API_BASE_URL}/auth/callback`,
      },
    });
    setBusy(false);
    if (err) {
      feedback.error();
      return setError(friendlyAuthError(err.message));
    }
    if (!data.session) {
      feedback.success();
      return setInfo("Check your inbox to confirm your email, then come back and sign in.");
    }
    feedback.complete();
    router.replace("/(tabs)");
  }

  return (
    <Screen contentStyle={{ gap: 20 }}>
      <Wordmark />
      <View style={{ gap: 6 }}>
        <AppText variant="title">Create your account</AppText>
        <AppText color="muted">Free to start. Your projects sync between your phone and computer.</AppText>
      </View>
      <TextField label="Your name (optional)" value={name} onChangeText={setName} autoComplete="name" textContentType="name" placeholder="Ada Lovelace" />
      <TextField label="Email" value={email} onChangeText={setEmail} autoCapitalize="none" autoComplete="email" keyboardType="email-address" textContentType="emailAddress" placeholder="you@example.com" />
      <TextField label="Password" hint="8+ characters" value={password} onChangeText={setPassword} secureTextEntry autoComplete="new-password" textContentType="newPassword" placeholder="••••••••" onSubmitEditing={submit} />
      <Pressable
        onPress={() => setAgreed((v) => !v)}
        accessibilityRole="checkbox"
        accessibilityState={{ checked: agreed }}
        accessibilityLabel={`I'm ${MINIMUM_AGE} or older, and I agree to the Terms of Service and Privacy Policy`}
        style={{ flexDirection: "row", gap: 10, alignItems: "flex-start", minHeight: 44 }}
      >
        <Ionicons name={agreed ? "checkbox" : "square-outline"} size={22} color={agreed ? colors.accent : colors.muted} />
        <AppText variant="caption" style={{ flex: 1, fontSize: 14 }}>
          I&apos;m {MINIMUM_AGE} or older, and I agree to the{" "}
          <AppText variant="caption" style={{ color: colors.accent, fontSize: 14 }} onPress={() => WebBrowser.openBrowserAsync(`${API_BASE_URL}/terms`)} accessibilityRole="link">
            Terms of Service
          </AppText>{" "}
          and{" "}
          <AppText variant="caption" style={{ color: colors.accent, fontSize: 14 }} onPress={() => WebBrowser.openBrowserAsync(`${API_BASE_URL}/privacy`)} accessibilityRole="link">
            Privacy Policy
          </AppText>
          .
        </AppText>
      </Pressable>
      {error ? <Banner tone="danger" icon="alert-circle" text={error} /> : null}
      {info ? <Banner tone="success" icon="mail" text={info} /> : null}
      <Button title="Create account" size="lg" fullWidth loading={busy} onPress={submit} icon="sparkles" />
      <Link href="/(auth)/sign-in" replace style={{ alignSelf: "center" }}>
        <AppText color="muted">Already have an account? <AppText variant="bodyStrong" style={{ color: colors.accent }}>Sign in</AppText></AppText>
      </Link>
    </Screen>
  );
}
