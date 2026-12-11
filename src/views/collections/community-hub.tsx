import { BookmarkPlus, Check, GalleryVerticalEnd, Plus } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { useT } from "@/lib/i18n";
import { useScrollMemory } from "@/lib/view";
import { NativeBackScope } from "@/chrome/mac/native-back";
import { BackToTop } from "@/components/back-to-top";
import {
  MAX_COLLECTIONS,
  saveCommunityCollectionWithResult,
  useCollections,
} from "@/lib/collections";
import { useCurrentHandle } from "./community-share-button";
import type { CommunityCollection } from "@/lib/social/collections-sync";
import { deleteCollectionAcknowledged } from "@/lib/collection-publication";
import { CommunityCollectionCard } from "./community-collection-card";
import { CommunityCollectionEditor } from "./community-editor";
import { CommunityCollectionPage } from "./community-collection-page";
import { commitWithPageTransition } from "@/lib/page-transition";
import { pageOpening } from "@/lib/page-opening";
import { captureMembershipProfile } from "@/lib/membership-operations";
import { membershipFailureMessage } from "@/lib/membership-actions";

type Screen =
  | { kind: "grid" }
  | { kind: "editor"; id: string | null }
  | { kind: "page"; id: string };

function screenKey(screen: Screen): string {
  if (screen.kind === "grid") return "collections-hub";
  return `collections-hub:${screen.kind}:${screen.id ?? "new"}`;
}

export function CommunityCollectionsView({ active }: { active: boolean }) {
  const [screen, setScreen] = useState<Screen>({ kind: "grid" });
  const returnFocus = useRef<HTMLElement | null>(null);
  // Each screen changes like a page: out of the card or button pressed, and
  // back into it (page-opening.ts), else a cross-fade.
  const go = (next: Screen) =>
    commitWithPageTransition(
      () => setScreen(next),
      true,
      () => true,
      pageOpening(screenKey(screen), () => screenKey(next)),
    );
  const open = (next: Screen) => {
    if (screen.kind === "grid")
      returnFocus.current =
        document.activeElement instanceof HTMLElement ? document.activeElement : null;
    go(next);
  };
  const back = () => go({ kind: "grid" });
  useEffect(() => {
    if (!active || screen.kind !== "grid" || !returnFocus.current) return;
    const frame = requestAnimationFrame(() => {
      returnFocus.current?.focus({ preventScroll: true });
      returnFocus.current = null;
    });
    return () => cancelAnimationFrame(frame);
  }, [active, screen.kind]);

  return (
    <>
      <HubGrid
        active={active && screen.kind === "grid"}
        onOpen={(id) => open({ kind: "page", id })}
        onEdit={(id) => open({ kind: "editor", id })}
      />
      <NativeBackScope front={active}>
        {screen.kind === "editor" && (
          <CommunityCollectionEditor
            key={screen.id ?? "new"}
            id={screen.id}
            onBack={back}
            onSaved={(id) => go({ kind: "page", id })}
            onViewPage={(id) => go({ kind: "page", id })}
          />
        )}
        {screen.kind === "page" && (
          <CommunityCollectionPage
            id={screen.id}
            onBack={back}
            onEdit={(id) => go({ kind: "editor", id })}
          />
        )}
      </NativeBackScope>
    </>
  );
}

function HubGrid({
  active,
  onOpen,
  onEdit,
}: {
  active: boolean;
  onOpen: (id: string) => void;
  onEdit: (id: string | null) => void;
}) {
  const t = useT();
  const collections = useCollections();
  const scrollRef = useRef<HTMLElement>(null);
  useScrollMemory("collections-hub", scrollRef, active);
  const atMax = collections.length >= MAX_COLLECTIONS;

  // Nothing is made until the editor saves it.
  const create = () => {
    if (atMax) return;
    onEdit(null);
  };

  const remove: React.ComponentProps<typeof CommunityCollectionCard>["onDelete"] = (
    id,
    profile,
    token,
    localOnly,
  ) => deleteCollectionAcknowledged({ collectionId: id, profile, token, localOnly });

  return (
    <main
      ref={scrollRef}
      style={active ? undefined : { display: "none" }}
      data-mac-bleed
      className="mac-pad mac-page-top flex-1 overflow-y-auto px-5 pt-24 pb-20 sm:px-8 lg:px-12 lg:pt-28"
    >
      <div
        data-context-page-background
        className="mx-auto flex w-full max-w-[1500px] flex-col gap-10"
      >
        <header className="mac-page-head flex flex-wrap items-end justify-between gap-5">
          <div className="flex flex-col gap-1.5">
            <span className="mac-page-eyebrow text-[11px] font-bold uppercase tracking-[0.28em] text-ink-subtle">
              {t("Showcase")}
            </span>
            <h1 className="mac-page-title font-display text-[44px] font-medium leading-[1.02] tracking-tight text-ink">
              {t("Collections")}
            </h1>
            <p className="mac-page-sub max-w-xl text-[14px] leading-snug text-ink-muted">
              {t(
                "Curated, themed sets you can make beautiful. A Studio Ghibli shelf, the best heist movies, a marathon for a rainy weekend.",
              )}
            </p>
          </div>
          <button
            type="button"
            data-opens-page
            onClick={create}
            disabled={atMax}
            className="inline-flex h-11 items-center gap-2 rounded-full bg-ink px-5 text-[13px] font-semibold text-canvas transition-opacity duration-200 ease-out hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
          >
            <Plus size={17} strokeWidth={2.4} />
            {t("New collection")}
          </button>
        </header>

        <section data-context-page-background className="flex flex-col gap-5">
          <div className="flex items-baseline justify-between gap-4">
            <h2 className="mac-type-heading text-[16px] font-semibold text-ink">
              {t("My collections")}
            </h2>
            {collections.length > 0 && (
              <span className="text-[12px] tabular-nums text-ink-muted">
                {t("{n} / {max}", { n: collections.length, max: MAX_COLLECTIONS })}
              </span>
            )}
          </div>

          {collections.length === 0 ? (
            <EmptyCollections onCreate={create} />
          ) : (
            <div
              data-arrives=""
              className="grid gap-5"
              style={{ gridTemplateColumns: "repeat(auto-fill, minmax(280px, 1fr))" }}
            >
              {collections.map((collection) => (
                <CommunityCollectionCard
                  key={collection.id}
                  collection={collection}
                  onOpen={onOpen}
                  onEdit={onEdit}
                  onDelete={remove}
                />
              ))}
            </div>
          )}
        </section>
      </div>
      <BackToTop scrollRef={scrollRef} />
    </main>
  );
}

function EmptyCollections({ onCreate }: { onCreate: () => void }) {
  const t = useT();
  return (
    <div className="flex flex-col items-center gap-4 rounded-2xl border border-dashed border-edge-soft bg-canvas/30 px-8 py-20 text-center">
      <span className="flex h-14 w-14 items-center justify-center rounded-full bg-elevated/60 text-ink-subtle ring-1 ring-edge-soft/60">
        <GalleryVerticalEnd size={24} strokeWidth={1.6} />
      </span>
      <div className="flex flex-col gap-1.5">
        <h3 className="font-display text-[20px] font-medium text-ink">
          {t("Make your first collection")}
        </h3>
        <p className="max-w-sm text-[13px] leading-relaxed text-ink-muted">
          {t("Give it a cover, a background, and the titles you want to show off.")}
        </p>
      </div>
      <button
        type="button"
        onClick={onCreate}
        className="mt-1 inline-flex h-11 items-center gap-2 rounded-full bg-ink px-6 text-[13px] font-semibold text-canvas transition-opacity duration-200 ease-out hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-50"
      >
        <Plus size={17} strokeWidth={2.2} />
        {t("New collection")}
      </button>
    </div>
  );
}

export function SaveCollectionButton({ collection }: { collection: CommunityCollection }) {
  const t = useT();
  const [error, setError] = useState("");
  const collections = useCollections();
  const currentHandle = useCurrentHandle();
  const saved = collections.some(
    (c) => c.sourceHandle === collection.handle && c.sourceId === collection.id,
  );
  const isOwn = !!currentHandle && currentHandle.toLowerCase() === collection.handle.toLowerCase();
  if (isOwn) return null;
  return (
    <div className="flex flex-col items-end gap-1">
      <button
        type="button"
        onClick={() => {
          const profile = captureMembershipProfile();
          if (!profile) {
            setError(t("The active profile changed. Open the menu again."));
            return;
          }
          const result = saveCommunityCollectionWithResult(collection, profile);
          setError(
            result.result.status === "error" ? t(membershipFailureMessage(result.result)) : "",
          );
        }}
        disabled={saved}
        className={`inline-flex h-11 items-center gap-2 rounded-full px-5 text-[13px] font-semibold transition-opacity duration-200 ease-out ${
          saved
            ? "cursor-default border border-edge-soft bg-elevated/60 text-ink-muted"
            : "bg-ink text-canvas hover:opacity-90"
        }`}
      >
        {saved ? (
          <Check size={17} strokeWidth={2.4} />
        ) : (
          <BookmarkPlus size={17} strokeWidth={2.2} />
        )}
        {saved ? t("Saved to your collections") : t("Save to my collections")}
      </button>
      {error && (
        <p role="alert" className="max-w-xs text-xs text-danger">
          {error}
        </p>
      )}
    </div>
  );
}
