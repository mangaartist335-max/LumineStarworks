"use client";

import { Plus, Trash2 } from "lucide-react";
import { useEffect, useState } from "react";
import { Field, Notice } from "./ui";
import {
  checkDraft,
  nextQuestionId,
  STUDIO_VARIANTS,
  toInput,
  type CampaignDraft,
  type QuestionDraft,
} from "@/lib/campaign";
import { friendlyError } from "@/lib/errors";
import { CAMPAIGN_TYPES, formatMoney, parseMoney } from "@/lib/format";
import { rpc } from "@/lib/supabase";

interface Quote {
  pricing_policy_version: number;
  listener_budget_minor: number;
  service_fee_minor: number;
  processing_fee_minor: number;
  total_price_minor: number;
  listener_allocation_bps: number;
  disclosure: string;
}

export function CampaignForm({
  initial,
  onSave,
  saving,
}: {
  initial: CampaignDraft;
  onSave: (input: Record<string, unknown>) => Promise<void>;
  saving: boolean;
}) {
  const [d, setD] = useState<CampaignDraft>(initial);
  const [quote, setQuote] = useState<Quote | null>(null);
  const [quoteError, setQuoteError] = useState<string | null>(null);
  const [problems, setProblems] = useState<string[]>([]);
  const set = <K extends keyof CampaignDraft>(key: K, value: CampaignDraft[K]) => setD((prev) => ({ ...prev, [key]: value }));

  // The server's quote (the only price that counts), refreshed as you type.
  useEffect(() => {
    const reward = parseMoney(d.reward);
    const participants = Number(d.participants);
    if (!reward || !Number.isInteger(participants) || participants < 1) return;
    const t = setTimeout(() => {
      rpc<Quote>("quote_campaign_price", { p_reward_minor: reward, p_participants: participants, p_currency: "USD" })
        .then((q) => {
          setQuote(q);
          setQuoteError(null);
        })
        .catch((err) => {
          setQuote(null);
          setQuoteError(friendlyError(err).message);
        });
    }, 300);
    return () => clearTimeout(t);
  }, [d.reward, d.participants]);

  const updateQuestion = (i: number, patch: Partial<QuestionDraft>) =>
    set("questions", d.questions.map((q, j) => (j === i ? { ...q, ...patch } : q)));

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    const found = checkDraft(d).map((p) => p.message);
    setProblems(found);
    if (found.length > 0) return;
    await onSave(toInput(d));
  }

  const inputsValid = Boolean(parseMoney(d.reward)) && Number.isInteger(Number(d.participants)) && Number(d.participants) >= 1;
  const shownQuote = inputsValid ? quote : null;
  const isListening = d.campaignType !== "commercial_research" || d.requiresListening;

  return (
    <form className="stack" onSubmit={submit} style={{ gap: 18 }}>
      <div className="card stack">
        <h2>Campaign type</h2>
        <div className="grid two">
          {(["sponsored_listening", "artist_discovery", "audio_evaluation", "commercial_research"] as const).map((type) => (
            <label key={type} className="card flat check" style={{ cursor: "pointer", border: d.campaignType === type ? "1px solid var(--primary)" : undefined }}>
              <input type="radio" name="type" checked={d.campaignType === type} onChange={() => set("campaignType", type)} />
              <span><strong style={{ color: "var(--text)" }}>{CAMPAIGN_TYPES[type].label}</strong><br />{CAMPAIGN_TYPES[type].blurb}</span>
            </label>
          ))}
        </div>
        <p className="small muted" style={{ margin: 0 }}>Partner activities (surveys and offers from approved partners) are prepared but not available in this phase.</p>
      </div>

      <div className="card stack">
        <h2>Details</h2>
        <Field label="Campaign name" htmlFor="c-name">
          <input id="c-name" value={d.name} onChange={(e) => set("name", e.target.value)} maxLength={80} />
        </Field>
        <Field label="Description (shown to listeners)" htmlFor="c-desc">
          <textarea id="c-desc" value={d.description} onChange={(e) => set("description", e.target.value)} maxLength={2000} />
        </Field>
        <Field label="Commercial objective (for MoneyBeats review)" htmlFor="c-obj">
          <textarea id="c-obj" value={d.objective} onChange={(e) => set("objective", e.target.value)} maxLength={500} />
        </Field>
        <div className="grid two">
          <Field label="Starts" htmlFor="c-start"><input id="c-start" type="datetime-local" value={d.startsAt} onChange={(e) => set("startsAt", e.target.value)} /></Field>
          <Field label="Ends" htmlFor="c-end"><input id="c-end" type="datetime-local" value={d.endsAt} onChange={(e) => set("endsAt", e.target.value)} /></Field>
        </div>
        <Field label="Countries" htmlFor="c-countries" help="Two-letter codes separated by commas (US, CA), or * for everywhere MoneyBeats operates.">
          <input id="c-countries" value={d.countries} onChange={(e) => set("countries", e.target.value)} />
        </Field>
        <p className="small muted" style={{ margin: 0 }}>Participants must be at least 18 (set by the pricing policy).</p>
      </div>

      <div className="card stack">
        <h2>Reward and participants</h2>
        <div className="grid two">
          <Field label="Reward per accepted completion (USD)" htmlFor="c-reward" help="Suggested: 5.00, 7.50 or 10.00.">
            <input id="c-reward" inputMode="decimal" value={d.reward} onChange={(e) => set("reward", e.target.value)} />
          </Field>
          <Field label="Maximum participants" htmlFor="c-participants">
            <input id="c-participants" inputMode="numeric" value={d.participants} onChange={(e) => set("participants", e.target.value.replace(/\D/g, ""))} />
          </Field>
        </div>
        <div className="row">
          {["5.00", "7.50", "10.00"].map((r) => (
            <button type="button" key={r} className={`btn small ${d.reward === r ? "primary" : ""}`} onClick={() => set("reward", r)}>${r}</button>
          ))}
        </div>
        {quoteError && inputsValid ? <Notice tone="red">{quoteError}</Notice> : null}
        {shownQuote ? (
          <div className="card flat" aria-live="polite">
            <div className="table-wrap">
              <table>
                <tbody>
                  <tr><td>Listener reward budget</td><td className="num">{formatMoney(shownQuote.listener_budget_minor)}</td></tr>
                  <tr><td>MoneyBeats service fee</td><td className="num">{formatMoney(shownQuote.service_fee_minor)}</td></tr>
                  {shownQuote.processing_fee_minor > 0 ? <tr><td>Payment processing</td><td className="num">{formatMoney(shownQuote.processing_fee_minor)}</td></tr> : null}
                  <tr><td><strong>Campaign price</strong></td><td className="num"><strong data-testid="quote-total">{formatMoney(shownQuote.total_price_minor)}</strong></td></tr>
                </tbody>
              </table>
            </div>
            <p className="small muted" style={{ marginBottom: 0 }}>{shownQuote.disclosure} Pricing policy v{shownQuote.pricing_policy_version}.</p>
          </div>
        ) : null}
      </div>

      <div className="card stack">
        <h2>What listeners do</h2>
        {d.campaignType === "commercial_research" ? (
          <label className="check">
            <input type="checkbox" checked={d.requiresListening} onChange={(e) => set("requiresListening", e.target.checked)} />
            <span>Include a listening session before the questions</span>
          </label>
        ) : null}
        {isListening ? (
          <div className="grid three">
            <Field label="Required completion (%)" htmlFor="c-comp"><input id="c-comp" inputMode="numeric" value={d.completionPct} onChange={(e) => set("completionPct", e.target.value)} /></Field>
            <Field label="Minimum listening (seconds)" htmlFor="c-min"><input id="c-min" inputMode="numeric" value={d.minListenSeconds} onChange={(e) => set("minListenSeconds", e.target.value)} /></Field>
            <Field label="Estimated time (minutes)" htmlFor="c-est"><input id="c-est" inputMode="numeric" value={d.estimatedMinutes} onChange={(e) => set("estimatedMinutes", e.target.value)} /></Field>
            <Field label="Slowest playback speed" htmlFor="c-smin"><input id="c-smin" inputMode="decimal" value={d.speedMin} onChange={(e) => set("speedMin", e.target.value)} /></Field>
            <Field label="Fastest playback speed" htmlFor="c-smax"><input id="c-smax" inputMode="decimal" value={d.speedMax} onChange={(e) => set("speedMax", e.target.value)} /></Field>
            <Field label="Replays" htmlFor="c-replay">
              <select id="c-replay" value={d.replayPolicy} onChange={(e) => set("replayPolicy", e.target.value as CampaignDraft["replayPolicy"])}>
                <option value="retry_until_expiry">May try again while their place is reserved</option>
                <option value="single_attempt">One attempt only</option>
              </select>
            </Field>
          </div>
        ) : null}
        {d.campaignType === "artist_discovery" ? (
          <div className="stack">
            <h3>Your track</h3>
            <div className="grid two">
              <Field label="Track title" htmlFor="t-title"><input id="t-title" value={d.trackTitle} onChange={(e) => set("trackTitle", e.target.value)} /></Field>
              <Field label="Artist" htmlFor="t-artist"><input id="t-artist" value={d.trackArtist} onChange={(e) => set("trackArtist", e.target.value)} /></Field>
              <Field label="Rights holder" htmlFor="t-holder"><input id="t-holder" value={d.rightsHolder} onChange={(e) => set("rightsHolder", e.target.value)} /></Field>
              <Field label="Your rights" htmlFor="t-basis">
                <select id="t-basis" value={d.rightsBasis} onChange={(e) => set("rightsBasis", e.target.value as CampaignDraft["rightsBasis"])}>
                  <option value="own_rights">I own the rights</option>
                  <option value="licensed">Licensed for this use</option>
                  <option value="label_authorized">Authorised by the label</option>
                </select>
              </Field>
            </div>
            <Field label="Rights documentation reference (optional)" htmlFor="t-ref" help="A contract number, licence id or link MoneyBeats reviewers can check.">
              <input id="t-ref" value={d.rightsReference} onChange={(e) => set("rightsReference", e.target.value)} />
            </Field>
            <label className="check">
              <input type="checkbox" checked={d.rightsConfirmed} onChange={(e) => set("rightsConfirmed", e.target.checked)} />
              <span>I confirm we hold the rights to share this recording with campaign participants for listening and feedback.</span>
            </label>
            <p className="small muted" style={{ margin: 0 }}>You&apos;ll upload the MP3 after saving. Feedback is honest feedback: campaigns never guarantee positive reviews, playlist placement or streams.</p>
          </div>
        ) : null}
        {d.campaignType === "audio_evaluation" ? (
          <div className="grid two">
            {(["variantA", "variantB"] as const).map((key, i) => (
              <Field key={key} label={`Version ${i === 0 ? "A" : "B"} (Audio Studio setting)`} htmlFor={key}>
                <select id={key} value={d[key]} onChange={(e) => set(key, e.target.value)}>
                  {Object.keys(STUDIO_VARIANTS).map((v) => <option key={v}>{v}</option>)}
                </select>
              </Field>
            ))}
            <p className="small muted" style={{ margin: 0 }}>Listeners compare both on one of their own songs. A &quot;which sounded better&quot; question is added for you.</p>
          </div>
        ) : null}
      </div>

      <div className="card stack">
        <div className="spread">
          <h2>Feedback questions</h2>
          <button type="button" className="btn small" disabled={d.questions.length >= 10}
            onClick={() => set("questions", [...d.questions, { id: nextQuestionId(d.questions), kind: "scale", prompt: "", options: "", scaleMax: 5, required: true }])}>
            <Plus size={14} /> Add question
          </button>
        </div>
        {d.questions.length === 0 ? <p className="muted small" style={{ margin: 0 }}>Optional (required for research). Up to 10 questions.</p> : null}
        {d.questions.map((q, i) => (
          <div key={q.id} className="card flat stack">
            <div className="spread">
              <strong>Question {i + 1}</strong>
              <button type="button" className="btn small danger" onClick={() => set("questions", d.questions.filter((_, j) => j !== i))} aria-label={`Remove question ${i + 1}`}><Trash2 size={14} /></button>
            </div>
            <Field label="Question" htmlFor={`${q.id}-prompt`}><input id={`${q.id}-prompt`} value={q.prompt} onChange={(e) => updateQuestion(i, { prompt: e.target.value })} maxLength={200} /></Field>
            <div className="grid two">
              <Field label="Answer type" htmlFor={`${q.id}-kind`}>
                <select id={`${q.id}-kind`} value={q.kind} onChange={(e) => updateQuestion(i, { kind: e.target.value as QuestionDraft["kind"] })}>
                  <option value="scale">Rating scale</option>
                  <option value="single_choice">Choose one</option>
                  <option value="text">Short text</option>
                </select>
              </Field>
              {q.kind === "scale" ? (
                <Field label="Scale" htmlFor={`${q.id}-scale`}>
                  <select id={`${q.id}-scale`} value={q.scaleMax} onChange={(e) => updateQuestion(i, { scaleMax: Number(e.target.value) })}>
                    {[5, 7, 10].map((n) => <option key={n} value={n}>1 to {n}</option>)}
                  </select>
                </Field>
              ) : null}
            </div>
            {q.kind === "single_choice" ? (
              <Field label="Choices (one per line)" htmlFor={`${q.id}-opts`}><textarea id={`${q.id}-opts`} value={q.options} onChange={(e) => updateQuestion(i, { options: e.target.value })} /></Field>
            ) : null}
            <label className="check"><input type="checkbox" checked={q.required} onChange={(e) => updateQuestion(i, { required: e.target.checked })} /> <span>Required</span></label>
          </div>
        ))}
      </div>

      <div className="card stack">
        <h2>Consent</h2>
        <Field label="Why you're running this campaign (shown to listeners before they join)" htmlFor="c-purpose">
          <textarea id="c-purpose" value={d.purpose} onChange={(e) => set("purpose", e.target.value)} maxLength={300} />
        </Field>
        <Field label="How long results are kept (days)" htmlFor="c-retention" help="Between 30 and 730 days.">
          <input id="c-retention" inputMode="numeric" value={d.retentionDays} onChange={(e) => set("retentionDays", e.target.value)} />
        </Field>
        <Notice>
          Listeners always see who sponsors the campaign, what is collected (only {isListening ? "a listening summary, " : ""}their answers and an eligibility confirmation), why, how long it&apos;s kept and the reward. You receive combined, anonymous results only, never names, emails, music files or listening histories.
        </Notice>
      </div>

      {problems.length > 0 ? (
        <Notice tone="red"><ul style={{ margin: 0, paddingLeft: 18 }}>{problems.map((p) => <li key={p}>{p}</li>)}</ul></Notice>
      ) : null}
      <button className="btn primary block" disabled={saving}>{saving ? "Saving…" : "Save draft"}</button>
    </form>
  );
}
