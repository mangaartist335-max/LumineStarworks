"use client";

import { ArrowRight, AudioLines, FlaskConical, Headphones, ShieldCheck, Sparkles } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect } from "react";
import { Brand, NotConfigured } from "@/components/brand";
import { useSession } from "@/lib/session";

const FEATURES = [
  { icon: <Headphones size={22} />, title: "Sponsored listening", text: "Fund relaxed listening sessions where people enjoy their own music. No files are ever uploaded." },
  { icon: <Sparkles size={22} />, title: "Artist discovery", text: "Share your authorised track with listeners who chose to hear something new, and read their honest feedback." },
  { icon: <AudioLines size={22} />, title: "Audio evaluation", text: "Compare sound settings and playback effects with MoneyBeats Audio Studio on real listening." },
  { icon: <FlaskConical size={22} />, title: "Voluntary research", text: "Ask clear questions about music preferences, with informed consent and combined, anonymous results." },
];

export default function Landing() {
  const { configured, ready, session, access } = useSession();
  const router = useRouter();

  useEffect(() => {
    if (ready && session && access) router.replace(access.organizations.length > 0 ? "/dashboard" : access.staff_roles.length > 0 ? "/admin" : "/onboarding");
  }, [ready, session, access, router]);

  if (!configured) return <NotConfigured />;

  return (
    <div style={{ minHeight: "100vh", background: "radial-gradient(circle at 15% 0%, rgba(52,120,246,0.22), transparent 45%), var(--bg)" }}>
      <header className="spread" style={{ padding: "20px 24px", maxWidth: 1080, margin: "0 auto" }}>
        <Brand />
        <div className="row">
          <Link className="btn" href="/login">Sign in</Link>
          <Link className="btn primary" href="/register">Create a business account</Link>
        </div>
      </header>
      <section className="hero stack">
        <span className="badge blue" style={{ alignSelf: "flex-start" }}>MoneyBeats Business · early access</span>
        <h1>
          Fund listening that <span className="gradient-text">rewards real listeners</span>.
        </h1>
        <p className="muted" style={{ fontSize: 18, maxWidth: 680 }}>
          Musicians, labels, sponsors and audio companies run reviewed campaigns with MoneyBeats listeners. Every
          campaign is funded up front, and half of each campaign&apos;s price is set aside for the people who take part.
        </p>
        <div className="row">
          <Link className="btn primary" href="/register">Get started <ArrowRight size={16} /></Link>
          <Link className="btn" href="/login">I already have an account</Link>
        </div>
        <div className="notice" style={{ maxWidth: 760 }}>
          <ShieldCheck size={18} color="var(--ice)" />
          <div>
            Real-money campaigns open once MoneyBeats&apos; commercial, legal and payment approvals are complete.
            Until then you can set up your organisation, design campaigns and try everything with clearly labelled
            sandbox test campaigns.
          </div>
        </div>
      </section>
      <section className="grid four" style={{ maxWidth: 1080, margin: "0 auto", padding: "0 24px 72px" }}>
        {FEATURES.map((f) => (
          <div key={f.title} className="card stack" style={{ gap: 10 }}>
            <span style={{ color: "var(--primary)" }}>{f.icon}</span>
            <h3>{f.title}</h3>
            <p className="muted small" style={{ margin: 0 }}>{f.text}</p>
          </div>
        ))}
      </section>
    </div>
  );
}
