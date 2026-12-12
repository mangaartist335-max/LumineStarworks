import { ImageResponse } from "next/og";

export const alt = "BuildBrief — Turn your idea into a working app. Describe it. Plan it. Play it.";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

// The default social sharing image for every page.
export default function OpengraphImage() {
  const waves = Array.from({ length: 7 }, (_, i) => i);
  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
          justifyContent: "center",
          background: "radial-gradient(70% 60% at 50% 40%, #2a1d5c 0%, #101321 55%, #0b0b10 100%)",
          color: "white",
          fontFamily: "sans-serif",
          position: "relative",
        }}
      >
        {waves.map((i) => (
          <div
            key={i}
            style={{
              position: "absolute",
              left: -100,
              right: -100,
              top: 70 + i * 26,
              height: 260,
              borderRadius: "50%",
              borderBottom: `1.5px solid rgba(169,154,248,${0.12 + i * 0.05})`,
              display: "flex",
            }}
          />
        ))}
        <div
          style={{
            width: 112,
            height: 112,
            borderRadius: 30,
            background: "linear-gradient(135deg, #5579EF, #8D5CF3)",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            fontSize: 64,
            fontWeight: 700,
            boxShadow: "0 20px 80px rgba(141,92,243,0.6)",
          }}
        >
          B
        </div>
        <div style={{ marginTop: 40, fontSize: 64, fontWeight: 700, letterSpacing: -2, display: "flex" }}>
          Turn your idea into a working app.
        </div>
        <div style={{ marginTop: 16, fontSize: 30, color: "#A0A0B8", display: "flex" }}>Describe it. Plan it. Play it.</div>
        <div style={{ position: "absolute", bottom: 36, fontSize: 20, color: "#A99AF8", letterSpacing: 4, display: "flex" }}>
          BUILDBRIEF · A LUMINE STARWORKS PRODUCT
        </div>
      </div>
    ),
    size,
  );
}
