"use client";
/* eslint-disable @next/next/no-img-element -- card art comes from the catalog's CDN */

import { Brush, LayoutGrid, Layers, Package, Sparkles, type LucideIcon } from "lucide-react";
import Link from "next/link";
import { useEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import { ProductImage } from "@/components/product/product-image";
import { withEditionArt } from "@/lib/editions";
import { isCodeCard, isOversized } from "@/lib/explore/movers";
import type { Theme } from "@/lib/explore/themes";
import type { ExploreProduct, ExploreSet } from "@/lib/explore/types";
import { money } from "@/lib/format";
import { cn } from "@/lib/utils";
import { hitHref, WishButton, type HomeHit } from "./home-pieces";

/**
 * Home's spotlights (the app's `Spotlights.swift`): a big poster every few rows, in Card of the
 * day's look (the art blurred behind, a soft glow, a slanted tag in the corner, a display title,
 * one line, buttons), so Home isn't only rows. Four kinds: a grail card, an artist, a set, a
 * best-selling box. Nothing moves.
 */

const PURPLE = "#A584FF";
const BLUE = "#5B82FF";

type Tone = "purple" | "blue" | "plan";
const TONES: Record<Tone, { color: string; tag: string; ink: string }> = {
  // Every spotlight wears the Newest set tag (the owner's pick); the glow keeps its own colour.
  purple: { color: PURPLE, tag: "tag-blue", ink: "" },
  blue: { color: BLUE, tag: "tag-blue", ink: "" },
  // The Grail spotlight wears the Newest set tag (the owner's pick): plan blue, white text.
  plan: { color: "#2F5BFF", tag: "tag-blue", ink: "" },
};

const pictured = (hit: ExploreProduct) => withEditionArt(hit.product, hit.printing);

/** Never shown where people browse: oversized (jumbo) cards and code cards. */
const browsable = (hit: ExploreProduct) => !isOversized(hit.product) && !isCodeCard(hit.product);

/** "Dugtrio - 5/100 (EX Crystal Guardians)" → "Dugtrio": the line under it says which. */
export function shortCardName(name: string): string {
  const at = name.indexOf(" - ");
  return at > 0 && /\d/.test(name.charAt(at + 3)) ? name.slice(0, at) : name;
}

// MARK: Picking

/**
 * This visit's spotlights, from what Home already has: the priciest single across the collections
 * shown (Card of the day's card excluded), the illustrator who drew most of their cards, and the
 * top best-selling box (else the hottest).
 */
export function pickSpotlights(
  shown: Theme[],
  market: { bestSellers?: HomeHit[]; hotSealed?: HomeHit[] },
  opts: { starId?: string; fits?: (h: ExploreProduct) => boolean } = {},
): { grail: HomeHit | null; artist: string | null; sealed: HomeHit | null } {
  const fits = opts.fits ?? (() => true);
  const seen = new Set<string>();
  const cards = shown
    .flatMap((t) => t.hits)
    .filter((h) => h.product.kind === "single" && browsable(h) && h.product.id !== opts.starId && fits(h) && !seen.has(h.product.id) && seen.add(h.product.id));
  let grail: HomeHit | null = null;
  for (const c of cards) if ((c.market ?? 0) >= 50 && (c.market ?? 0) > (grail?.market ?? 0)) grail = c;
  const counts = new Map<string, number>();
  for (const c of cards) if (c.product.artist) counts.set(c.product.artist, (counts.get(c.product.artist) ?? 0) + 1);
  let artist: string | null = null;
  for (const [name, n] of counts) {
    const best = artist === null ? -1 : counts.get(artist)!;
    if (n > best || (n === best && name < artist!)) artist = name;
  }
  artist ??= grail?.product.artist ?? null;
  const sealed = (market.bestSellers ?? []).find((h) => browsable(h) && fits(h)) ?? (market.hotSealed ?? []).find((h) => browsable(h) && fits(h)) ?? null;
  return { grail, artist, sealed };
}

/** Drawn once per page load, so the set spotlight stays put while the page is open. */
const setDraw = Math.random();

/** A released Pokémon set with our own art, not the newest (it has its own showcase), at random. */
export function pickSpotlitSet(recent: ExploreSet[]): ExploreSet | null {
  const pool = recent.slice(1).filter((s) => s.loaded && (s.iconUrl ?? "").includes("/sets/pokemon") && s.gameName.toLowerCase().startsWith("pok"));
  return pool.length ? pool[Math.floor(setDraw * pool.length)] : null;
}

/** True once the element has come within a screen or so of the viewport (then stays true). */
function useNear<T extends Element>(): [RefObject<T | null>, boolean] {
  const ref = useRef<T>(null);
  const [near, setNear] = useState(false);
  useEffect(() => {
    const el = ref.current;
    if (!el || near) return;
    if (typeof IntersectionObserver === "undefined") {
      setNear(true);
      return;
    }
    const io = new IntersectionObserver((entries) => entries.some((e) => e.isIntersecting) && setNear(true), { rootMargin: "800px 0px" });
    io.observe(el);
    return () => io.disconnect();
  }, [near]);
  return [ref, near];
}

/** Holds a spotlight's place (taking no room) until it's near, then until its cards arrive. */
function Waiting({ refTo }: { refTo: RefObject<HTMLDivElement | null> }) {
  return <div ref={refTo} aria-hidden className="pointer-events-none absolute h-px w-px" />;
}

// MARK: The poster

/** The poster every spotlight shares. */
function SpotlightPanel({ tag, tone, icon: Icon, backdrop, title, line, center, buttons }: { tag: string; tone: Tone; icon: LucideIcon; backdrop: string | null; title: string; line: ReactNode; center: ReactNode; buttons: ReactNode }) {
  const t = TONES[tone];
  return (
    <section className="relative isolate overflow-hidden rounded-[24px] border border-white/12 bg-[#080808] sm:max-w-xl">
      {backdrop && <img src={backdrop} alt="" aria-hidden loading="lazy" className="absolute inset-0 -z-10 h-full w-full scale-[1.4] object-cover opacity-45 blur-[40px]" />}
      <div aria-hidden className="absolute inset-0 -z-10 bg-[linear-gradient(to_bottom,rgb(0_0_0/0.05),rgb(0_0_0/0.5),rgb(0_0_0/0.92))]" />
      <span className={cn("tag-skew absolute left-4 top-4 z-10", t.ink, t.tag)}>
        <Icon className="size-3" /> {tag}
      </span>
      <div className="relative flex justify-center pb-[22px] pt-[52px]">
        <span aria-hidden className="absolute inset-0" style={{ background: `radial-gradient(190px 190px at 50% 50%, color-mix(in srgb, ${t.color} 30%, transparent), transparent)` }} />
        <div className="relative">{center}</div>
      </div>
      <div className="flex flex-col items-center gap-2.5 px-[18px] pb-[18px] text-center">
        <h2 className="line-clamp-2 text-balance font-display text-[28px] leading-[1.05] tracking-[-0.032em]">{title}</h2>
        <p className="line-clamp-2 text-[14px] text-muted">{line}</p>
        <div className="mt-2 flex w-full max-w-[420px] gap-2.5">{buttons}</div>
      </div>
    </section>
  );
}

/** Card of the day's light button. */
function LightButton({ href, icon: Icon, children }: { href: string; icon: LucideIcon; children: ReactNode }) {
  return (
    <Link href={href} className="btn-3d btn-3d-light flex h-12 flex-1 items-center justify-center gap-2 rounded-[14px] bg-[#f5f5f7] px-2.5 text-[16px] font-semibold text-[#0b0b0c]">
      <Icon className="size-4 shrink-0" /> <span className="truncate">{children}</span>
    </Link>
  );
}

/** Three cards fanned, the middle one in front. */
function SpotlightFan({ hits }: { hits: ExploreProduct[] }) {
  const shown = hits.slice(0, 3);
  const mid = (shown.length - 1) / 2;
  return (
    <div className="relative h-[225px] w-[300px] max-w-[calc(100vw-64px)]">
      {shown.map((h, i) => {
        const side = i - mid;
        return (
          <div
            key={h.product.id}
            className="absolute left-1/2 top-0 -ml-[70px] h-[195px] w-[140px]"
            style={{ transform: `translate(${side * 78}px, ${Math.abs(side) * 14}px) rotate(${side * 9}deg)`, zIndex: side === 0 ? 2 : 1 }}
          >
            <ProductImage product={pictured(h)} size="md" className="h-full w-full shadow-[0_8px_28px_rgb(0_0_0/0.55)]" />
          </div>
        );
      })}
    </div>
  );
}

// MARK: The four kinds

/** One standout card, big (a grail from this visit's collections). */
export function CardSpotlight({ hit }: { hit: HomeHit }) {
  const p = pictured(hit);
  const href = hitHref(hit);
  return (
    <SpotlightPanel
      tag="Grail spotlight"
      tone="plan"
      icon={Sparkles}
      backdrop={p.imageUrl ?? null}
      title={shortCardName(p.name)}
      line={
        <>
          {p.setName}
          <span className="tabular font-semibold text-white">
            {p.setName ? "  •  " : ""}
            {money(hit.market)}
          </span>
        </>
      }
      center={
        <Link href={href} aria-label={p.name} className="block">
          <ProductImage product={p} size="lg" className="h-[293px] w-[210px] shadow-[0_14px_48px_rgb(0_0_0/0.6)]" />
        </Link>
      }
      buttons={
        <>
          <LightButton href={href} icon={Layers}>
            View card
          </LightButton>
          <WishButton hit={hit} />
        </>
      }
    />
  );
}

/** An illustrator: three of their priciest cards fanned, and the way to every card they drew. */
export function ArtistSpotlight({ name }: { name: string }) {
  const [ref, near] = useNear<HTMLDivElement>();
  const [cards, setCards] = useState<ExploreProduct[] | null>(null);
  useEffect(() => {
    if (!near) return;
    let live = true;
    fetch(`/api/artists/${encodeURIComponent(name)}`)
      .then((r) => (r.ok ? r.json() : { cards: [] }))
      .then((b: { cards?: ExploreProduct[] }) => {
        if (!live) return;
        const priced = (b.cards ?? []).filter((c) => c.market !== null && browsable(c));
        setCards(priced.sort((a, b) => (b.market ?? 0) - (a.market ?? 0)));
      })
      .catch(() => live && setCards([]));
    return () => {
      live = false;
    };
  }, [near, name]);
  if (!cards || cards.length < 3) return cards ? null : <Waiting refTo={ref} />;
  return (
    <SpotlightPanel
      tag="Artist spotlight"
      tone="purple"
      icon={Brush}
      backdrop={pictured(cards[0]).imageUrl ?? null}
      title={name}
      line={`Illustrator  •  ${cards.length.toLocaleString()} cards`}
      center={<SpotlightFan hits={cards} />}
      buttons={
        <LightButton href={`/artist/${encodeURIComponent(name)}`} icon={Brush}>
          Every card they drew
        </LightButton>
      }
    />
  );
}

/** A set: its own banner art behind, its top three singles fanned, its top pull, and the way in. */
export function SetSpotlight({ set }: { set: ExploreSet }) {
  const [ref, near] = useNear<HTMLDivElement>();
  const [hits, setHits] = useState<ExploreProduct[] | null>(null);
  useEffect(() => {
    if (!near) return;
    let live = true;
    fetch(`/api/explore/sets/${encodeURIComponent(set.slug)}`)
      .then((r) => (r.ok ? r.json() : null))
      .then((b: { products?: ExploreProduct[] } | null) => {
        if (!live) return;
        const singles = (b?.products ?? []).filter((p) => p.product.kind === "single" && p.market !== null && browsable(p));
        setHits(singles.sort((a, b) => (b.market ?? 0) - (a.market ?? 0)).slice(0, 3));
      })
      .catch(() => live && setHits([]));
    return () => {
      live = false;
    };
  }, [near, set.slug]);
  if (!hits || hits.length < 3) return hits ? null : <Waiting refTo={ref} />;
  const top = hits[0];
  return (
    <SpotlightPanel
      tag="Set spotlight"
      tone="blue"
      icon={Layers}
      backdrop={set.iconUrl ?? set.imageUrl}
      title={set.name}
      line={
        <>
          Top pull <span className="tabular font-semibold text-white">{money(top.market)}</span>
          {`  •  ${shortCardName(top.product.name)}`}
        </>
      }
      center={<SpotlightFan hits={hits} />}
      buttons={
        <LightButton href={`/explore/${encodeURIComponent(set.slug)}`} icon={LayoutGrid}>
          See the set
        </LightButton>
      }
    />
  );
}

/** A best-selling box, big in its well, with how many sold this year. */
export function SealedSpotlight({ hit }: { hit: HomeHit }) {
  const p = pictured(hit);
  const href = hitHref(hit);
  const sold = hit.soldYear ? `${hit.soldYear.toLocaleString()} sold this year` : null;
  return (
    <SpotlightPanel
      tag={sold ? "Best seller" : "Sealed spotlight"}
      tone="blue"
      icon={Package}
      backdrop={p.imageUrl ?? null}
      title={p.name}
      line={
        <>
          {sold ?? p.setName}
          <span className="tabular font-semibold text-white">{`  •  ${money(hit.market)}`}</span>
        </>
      }
      center={
        <Link href={href} aria-label={p.name} className="block">
          <ProductImage product={p} size="lg" className="size-[230px] rounded-[26px]" />
        </Link>
      }
      buttons={
        <>
          <LightButton href={href} icon={Package}>
            View product
          </LightButton>
          <WishButton hit={hit} />
        </>
      }
    />
  );
}
