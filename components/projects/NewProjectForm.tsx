"use client";

import Link from "next/link";
import { useEffect, useState, useSyncExternalStore, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { AlertCircle, Sparkles } from "lucide-react";
import { Button } from "@/components/ui/Button";
import { Input, Textarea, Select, Label } from "@/components/ui/Field";
import { GenerateLoadingOverlay } from "@/components/projects/GenerateLoadingOverlay";
import { PROJECT_TYPES, type ProjectType } from "@/lib/types";
import { playSfx } from "@/lib/sfx";

// Unfinished ideas are kept on this device so nothing is lost if you leave
// the page or lose your connection (listed in the Cookie Policy).
const DRAFT_KEY = "buildbrief:new-project-draft";

interface Draft {
  name: string;
  projectType: ProjectType;
  idea: string;
  targetUser: string;
  preferredTech: string;
  extraRequirements: string;
}

const EMPTY_DRAFT: Draft = {
  name: "",
  projectType: "Web App",
  idea: "",
  targetUser: "",
  preferredTech: "",
  extraRequirements: "",
};

function readDraftRaw(): string {
  try {
    return window.localStorage.getItem(DRAFT_KEY) ?? "";
  } catch {
    return "";
  }
}

function parseDraft(raw: string): Draft {
  try {
    const value = JSON.parse(raw) as Partial<Draft>;
    return {
      ...EMPTY_DRAFT,
      ...Object.fromEntries(Object.entries(value).filter(([, v]) => typeof v === "string")),
      projectType: PROJECT_TYPES.includes(value.projectType as ProjectType)
        ? (value.projectType as ProjectType)
        : EMPTY_DRAFT.projectType,
    };
  } catch {
    return EMPTY_DRAFT;
  }
}

function clearDraft() {
  try {
    window.localStorage.removeItem(DRAFT_KEY);
  } catch {
    // Nothing to clear.
  }
}

const noopSubscribe = () => () => {};

export function NewProjectForm() {
  // Read the saved draft after hydration (the server has none), then mount
  // the form with it.
  const raw = useSyncExternalStore(noopSubscribe, readDraftRaw, () => null);
  if (raw === null) {
    return <NewProjectFormInner key="loading" initial={EMPTY_DRAFT} restored={false} saveDraft={false} />;
  }
  const draft = raw ? parseDraft(raw) : EMPTY_DRAFT;
  return <NewProjectFormInner key="ready" initial={draft} restored={!!raw && !!draft.idea.trim()} saveDraft />;
}

function NewProjectFormInner({
  initial,
  restored,
  saveDraft,
}: {
  initial: Draft;
  restored: boolean;
  /** Off while the saved draft is still loading, so it isn't overwritten. */
  saveDraft: boolean;
}) {
  const router = useRouter();
  const [name, setName] = useState(initial.name);
  const [projectType, setProjectType] = useState<ProjectType>(initial.projectType);
  const [idea, setIdea] = useState(initial.idea);
  const [targetUser, setTargetUser] = useState(initial.targetUser);
  const [preferredTech, setPreferredTech] = useState(initial.preferredTech);
  const [extraRequirements, setExtraRequirements] = useState(initial.extraRequirements);
  const [showRestored, setShowRestored] = useState(restored);

  useEffect(() => {
    if (!saveDraft) return;
    const draft: Draft = { name, projectType, idea, targetUser, preferredTech, extraRequirements };
    const empty = Object.values({ ...draft, projectType: "" }).every((v) => !String(v).trim());
    try {
      if (empty) window.localStorage.removeItem(DRAFT_KEY);
      else window.localStorage.setItem(DRAFT_KEY, JSON.stringify(draft));
    } catch {
      // Storage blocked: the form still works, it just won't remember.
    }
  }, [saveDraft, name, projectType, idea, targetUser, preferredTech, extraRequirements]);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [canUpgrade, setCanUpgrade] = useState(false);

  async function handleSubmit(e: FormEvent) {
    e.preventDefault();
    setError(null);

    if (idea.trim().length < 20) {
      setError("Describe your idea in a bit more detail (at least 20 characters).");
      return;
    }

    setSubmitting(true);
    playSfx("start");
    try {
      const res = await fetch("/api/projects", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          name: name.trim() || "Untitled Project",
          projectType,
          idea: idea.trim(),
          targetUser: targetUser.trim() || "General users",
          preferredTech: preferredTech.trim() || null,
          extraRequirements: extraRequirements.trim() || null,
        }),
      });

      const data = await res.json();

      if (!res.ok) {
        playSfx("error");
        setError(data.error || "Something went wrong. Please try again.");
        setCanUpgrade(!!data.upgrade);
        setSubmitting(false);
        return;
      }

      clearDraft();
      router.push(`/projects/${data.project.id}`);
    } catch {
      playSfx("error");
      setError("Couldn't reach the server. Check your connection and try again.");
      setSubmitting(false);
    }
  }

  return (
    <>
      <GenerateLoadingOverlay active={submitting} />
      <form onSubmit={handleSubmit} className="space-y-6">
        {showRestored && (
          <p role="status" className="rounded-lg border border-border bg-background-elevated px-3.5 py-2.5 text-sm text-muted">
            We restored the idea you were working on.{" "}
            <button
              type="button"
              className="text-accent underline underline-offset-2"
              onClick={() => {
                clearDraft();
                setShowRestored(false);
                setName("");
                setProjectType(EMPTY_DRAFT.projectType);
                setIdea("");
                setTargetUser("");
                setPreferredTech("");
                setExtraRequirements("");
              }}
            >
              Start fresh
            </button>
          </p>
        )}
        <div className="grid gap-6 sm:grid-cols-2">
          <div>
            <Label htmlFor="name">Name</Label>
            <Input
              id="name"
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="DinoRun"
              maxLength={80}
            />
          </div>
          <div>
            <Label htmlFor="projectType">What kind of thing is it?</Label>
            <Select
              id="projectType"
              value={projectType}
              onChange={(e) => setProjectType(e.target.value as ProjectType)}
            >
              {PROJECT_TYPES.map((type) => (
                <option key={type} value={type}>
                  {type}
                </option>
              ))}
            </Select>
          </div>
        </div>

        <div>
          <Label htmlFor="idea" hint={`${idea.length} characters`}>
            Describe your idea
          </Label>
          <Textarea
            id="idea"
            value={idea}
            onChange={(e) => setIdea(e.target.value)}
            rows={6}
            placeholder="I want to build a dinosaur endless runner with unlockable skins, mobile controls, leaderboards, and a shop. Players tap to jump over obstacles, earn coins as they run, and can spend coins on new dinosaur skins..."
            required
          />
        </div>

        <div>
          <Label htmlFor="targetUser">Who is it for?</Label>
          <Input
            id="targetUser"
            value={targetUser}
            onChange={(e) => setTargetUser(e.target.value)}
            placeholder="Casual mobile gamers who play in short sessions"
          />
        </div>

        <div>
          <Label htmlFor="extraRequirements" hint="Optional">
            Anything else?
          </Label>
          <Input
            id="extraRequirements"
            value={extraRequirements}
            onChange={(e) => setExtraRequirements(e.target.value)}
            placeholder="e.g. dark mode, a cute pixel-art style, works offline"
          />
        </div>

        <details className="group rounded-lg border border-border px-4 py-3">
          <summary className="cursor-pointer list-none text-sm [&::-webkit-details-marker]:hidden text-muted hover:text-foreground">
            For developers <span className="text-muted-foreground">(optional)</span>
          </summary>
          <div className="mt-3">
            <Label htmlFor="preferredTech" hint="Optional">
              Preferred technology
            </Label>
            <Input
              id="preferredTech"
              value={preferredTech}
              onChange={(e) => setPreferredTech(e.target.value)}
              placeholder="e.g. React Native, or leave empty and we'll choose"
            />
          </div>
        </details>

        {error && (
          <div role="alert" className="flex items-start gap-2 rounded-lg border border-danger/30 bg-danger/10 px-3.5 py-3 text-sm text-danger">
            <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
            <span>
              {error}
              {canUpgrade && (
                <>
                  {" "}
                  <Link href="/pricing" className="font-medium underline underline-offset-2">
                    See plans
                  </Link>
                </>
              )}
            </span>
          </div>
        )}

        <p className="text-xs text-muted">
          Your project details are sent to our AI provider (Anthropic) to write your blueprint, and
          can&apos;t be used to train its models. Please leave out passwords and sensitive personal
          information. <Link href="/privacy" className="underline underline-offset-2">Privacy Policy</Link>
        </p>

        <Button type="submit" size="lg" className="w-full sm:w-auto" disabled={submitting}>
          <Sparkles className="h-4 w-4" aria-hidden="true" />
          Plan my app
        </Button>
      </form>
    </>
  );
}
