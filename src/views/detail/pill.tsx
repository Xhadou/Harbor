export function Pill({ children, onClick }: { children: React.ReactNode; onClick?: () => void }) {
  if (onClick) {
    return (
      <button
        type="button"
        data-opens-page="link"
        onClick={onClick}
        className="detail-pill flex items-center gap-1.5 rounded-full bg-canvas/85 px-3 py-1 transition-all hover:scale-[1.04] hover:bg-canvas"
      >
        {typeof children === "string" || typeof children === "number" ? (
          <bdi>{children}</bdi>
        ) : (
          children
        )}
      </button>
    );
  }
  return (
    <span className="detail-pill flex items-center gap-1.5 rounded-full bg-canvas/85 px-3 py-1">
      {typeof children === "string" || typeof children === "number" ? (
        <bdi>{children}</bdi>
      ) : (
        children
      )}
    </span>
  );
}
