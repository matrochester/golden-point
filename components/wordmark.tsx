export function Wordmark() {
  return (
    <div className="flex flex-col items-start gap-4">
      <span aria-hidden="true" className="bg-gold block size-3 rotate-45" />
      <div className="flex flex-col gap-2">
        <h1 className="font-display text-cream text-[2.5rem] leading-none tracking-tight">
          Golden Point
        </h1>
        <p className="text-gold text-xs font-medium tracking-[0.22em] uppercase">
          Rugby league, daily
        </p>
      </div>
    </div>
  );
}
