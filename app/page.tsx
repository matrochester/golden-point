import { Wordmark } from "@/components/wordmark";

const modes = [
  {
    name: "Modern",
    detail: "Seasons 2022–2026.",
  },
  {
    name: "Heritage",
    detail: "Everything before 2022.",
  },
] as const;

export default function Home() {
  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-md flex-col px-6 py-14">
      <Wordmark />
      <p className="text-cream mt-8 text-base leading-relaxed">
        Seven open prompts a day. Type an answer before the clock runs out. One
        attempt for each mode.
      </p>
      <section className="mt-10 flex flex-col gap-3" aria-label="Modes">
        {modes.map((mode) => (
          <article
            key={mode.name}
            className="border-line bg-field-deep rounded-2xl border px-4 py-4"
          >
            <h2 className="font-display text-gold-soft text-2xl">
              {mode.name}
            </h2>
            <p className="text-mist mt-1 text-sm leading-relaxed">
              {mode.detail}
            </p>
          </article>
        ))}
      </section>
      <p className="text-mist mt-10 text-sm leading-relaxed">
        Play is not open yet. This is the placeholder home while Golden Point is
        built.
      </p>
    </main>
  );
}
