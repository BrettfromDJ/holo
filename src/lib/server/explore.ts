import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { EMPTY_MARKET, eraOf, HOT_SEALED_MIN_PRICE, MOVER_MIN_PRICE, MOVERS_LIMIT, isBoosterBox, pickBestSellers, pickBoosterBoxes, pickMovers, type Era, type ExploreMarket, type MoverPriceRow } from "../explore/movers";
import type { ExploreProduct, ExploreSet } from "../explore/types";
import type { Product } from "../types";
import type { CatalogSetRow, Database, ProductRow } from "../supabase/database.types";
import { productFromRow } from "../supabase/mappers";
import { selectAll } from "./paging";
import { setArtFor } from "../set-art";
import { editionArtName, editionName, editionSlug, EDITIONS, isEditionSet, isFirstEditionPrinting, type Edition } from "../editions";
import { backedBySales, daysBefore, moveHeld, type PriceDay } from "../explore/price-days";
import { ebaySales } from "../pricing/ebay";
import { dbCached } from "./api-cache";

/**
 * The site's public address, for links to our own files (set art) that the app downloads. Vercel
 * names the production domain in VERCEL_PROJECT_PRODUCTION_URL; the request's own address can be
 * a deployment's private one (behind Vercel's login), which the app can't open. Falls back to the
 * request's address when not on Vercel (local development).
 */
export function publicOrigin(req: Request): string {
  const prod = process.env.VERCEL_PROJECT_PRODUCTION_URL;
  return prod ? `https://${prod.replace(/^https?:\/\//, "").replace(/\/$/, "")}` : new URL(req.url).origin;
}

/** Browsing is read from Supabase only — never from the TCG API. Cached at the CDN for ten minutes. */
export const EXPLORE_CACHE = "public, s-maxage=600, stale-while-revalidate=3600";

/**
 * The catalog index (every brand and set, plus the market rows) changes once a night: kept at the
 * CDN for six hours and served while it refreshes for a day, so a visit almost never waits for the
 * many reads that build it.
 */
export const EXPLORE_INDEX_CACHE = "public, s-maxage=21600, stale-while-revalidate=86400";

/**
 * A stored set as Explore sends it. Pokémon sets (English and Japanese) with our own artwork use it: the
 * background as the banner (`iconUrl`), with its logo and symbol; others keep TCG API's art.
 * `origin` makes our art's addresses absolute, for the app.
 */
export function setFromRow(r: CatalogSetRow, origin = "", edition?: Edition): ExploreSet {
  const art = setArtFor({ gameName: r.game_name, name: edition ? editionArtName(r.name, edition) : r.name, abbreviation: r.abbreviation });
  return {
    slug: edition ? editionSlug(r.slug, edition) : r.slug,
    gameSlug: r.game_slug,
    gameName: r.game_name,
    name: edition ? editionName(r.name, edition) : r.name,
    releaseDate: r.release_date,
    imageUrl: r.image_url,
    iconUrl: art ? origin + art.background : r.icon_url,
    logoUrl: art ? origin + art.logo : null,
    symbolUrl: art?.symbol ? origin + art.symbol : null,
    productCount: r.product_count,
    loaded: Boolean(r.products_synced_at),
    syncedAt: r.products_synced_at,
  };
}

/** A stored set as Explore lists it: old sets printed in both editions become two sets (1st Edition first). */
export function setsFromRow(r: CatalogSetRow, origin = ""): ExploreSet[] {
  return isEditionSet({ name: r.name, gameName: r.game_name }) ? EDITIONS.map((e) => setFromRow(r, origin, e)) : [setFromRow(r, origin)];
}

/** For one edition of a set: prefer that edition's printing when a card has both. */
export function editionPreference(edition: Edition): (printing: string) => boolean {
  return edition === "1st-edition" ? (p) => isFirstEditionPrinting(p) : (p) => !isFirstEditionPrinting(p);
}

/** Attach each product's stored price (default printing first). */
export async function withPrices(admin: SupabaseClient<Database>, rows: ProductRow[], prefer?: (printing: string) => boolean): Promise<ExploreProduct[]> {
  const ids = rows.map((r) => r.id);
  const prices = new Map<string, { printing: string; market_price: number | null; source_updated_at: string | null }>();
  // Brand names and release dates, from each product's set.
  const setIds = [...new Set(rows.map((r) => r.set_id).filter((x): x is string => Boolean(x)))];
  const brands = new Map<string, string>();
  const released = new Map<string, string>();
  // Prices and sets are independent: both at once. Several printings per product, so each
  // request stays well under the 1,000-row cap.
  const priceChunks: PromiseLike<void>[] = [];
  for (let i = 0; i < ids.length; i += 150) {
    priceChunks.push(
      admin
        .from("product_prices")
        .select("product_id, printing, market_price, source_updated_at")
        .in("product_id", ids.slice(i, i + 150))
        .then(({ data }) => {
          for (const p of data ?? []) {
            const prev = prices.get(p.product_id);
            // An edition's own printing first (when asked), then the row with a price, else the first.
            const wanted = (row: { printing: string }) => (prefer ? prefer(row.printing) : true);
            const better = !prev || (wanted(p) && !wanted(prev)) || (wanted(p) === wanted(prev) && prev.market_price === null && p.market_price !== null);
            if (better) prices.set(p.product_id, p);
          }
        }),
    );
  }
  const setChunks: PromiseLike<void>[] = [];
  for (let i = 0; i < setIds.length; i += 300) {
    setChunks.push(
      admin
        .from("catalog_sets")
        .select("slug, game_name, release_date")
        .in("slug", setIds.slice(i, i + 300))
        .then(({ data }) => {
          for (const s of data ?? []) {
            brands.set(s.slug, s.game_name);
            if (s.release_date) released.set(s.slug, s.release_date);
          }
        }),
    );
  }
  await Promise.all([...priceChunks, ...setChunks]);
  return rows.map((r) => {
    const p = prices.get(r.id);
    return {
      product: productFromRow(r),
      printing: p?.printing || null,
      market: p?.market_price === null || p?.market_price === undefined ? null : Number(p.market_price),
      priceUpdatedAt: p?.source_updated_at ?? null,
      gameName: r.set_id ? (brands.get(r.set_id) ?? null) : null,
      releaseDate: r.set_id ? (released.get(r.set_id) ?? null) : null,
    };
  });
}

/** Our kept daily prices for these movers, by "product|printing" (empty if the table isn't there). */
async function priceDaysFor(admin: SupabaseClient<Database>, movers: { product: Product; printing: string | null }[]): Promise<Map<string, PriceDay[]>> {
  const out = new Map<string, PriceDay[]>();
  const ids = [...new Set(movers.map((m) => m.product.id))];
  if (!ids.length) return out;
  const since = daysBefore(new Date().toISOString().slice(0, 10), 8);
  try {
    for (let i = 0; i < ids.length; i += 150) {
      const { data, error } = await admin.from("catalog_price_days").select("product_id, printing, day, market").in("product_id", ids.slice(i, i + 150)).gte("day", since);
      if (error) return out;
      for (const d of (data ?? []) as PriceDay[]) {
        const key = `${d.product_id}|${d.printing}`;
        out.set(key, [...(out.get(key) ?? []), d]);
      }
    }
  } catch {
    // No daily prices: every move counts as held.
  }
  return out;
}

/**
 * The movers whose price eBay's recent sales back (see `backedBySales`), checking at most `max`
 * of them (each a paid lookup, shared for a day). Any that can't be checked are kept.
 */
async function backedBySalesFirst<T extends { product: Product; printing: string | null; market: number | null }>(movers: T[], max: number): Promise<T[]> {
  const out: T[] = [];
  for (const [i, m] of movers.entries()) {
    if (i >= max || !m.product.id.startsWith("tcgapi:")) {
      out.push(m);
      continue;
    }
    try {
      const ebay = await dbCached(`ebay:${m.product.id}:${m.printing ?? ""}`, () => ebaySales(m.product.id.slice("tcgapi:".length), m.printing));
      if (backedBySales(m.market, ebay?.ungraded)) out.push(m);
    } catch {
      out.push(m);
    }
  }
  return out;
}

/** Release dates ("YYYY-MM-DD"), by set slug. */
async function releaseDates(admin: SupabaseClient<Database>, setIdList: (string | null)[]): Promise<Map<string, string>> {
  const setIds = [...new Set(setIdList.filter((x): x is string => Boolean(x)))];
  const dates = new Map<string, string>();
  for (let i = 0; i < setIds.length; i += 300) {
    const { data } = await admin.from("catalog_sets").select("slug, release_date").in("slug", setIds.slice(i, i + 300));
    for (const s of data ?? []) if (s.release_date) dates.set(s.slug, s.release_date);
  }
  return dates;
}

/** Brand names, from each product's set. */
async function brandNames(admin: SupabaseClient<Database>, setIdList: (string | null)[]): Promise<Map<string, string>> {
  const setIds = [...new Set(setIdList.filter((x): x is string => Boolean(x)))];
  const brands = new Map<string, string>();
  for (let i = 0; i < setIds.length; i += 300) {
    const { data } = await admin.from("catalog_sets").select("slug, game_name").in("slug", setIds.slice(i, i + 300));
    for (const s of data ?? []) brands.set(s.slug, s.game_name);
  }
  return brands;
}

const MOVER_COLUMNS = "product_id, printing, market_price, change_24h_pct, change_7d_pct, change_30d_pct, source_updated_at";
/** Price rows read per direction: more than shown, since sealed rows and extra printings drop out. */
const MOVER_SCAN = 150;
/** Rising rows read for hot sealed: singles fill the top of the list, so look further down it. */
const SEALED_SCAN = 1000;

async function productsById(admin: SupabaseClient<Database>, ids: string[]): Promise<Map<string, Product>> {
  const out = new Map<string, Product>();
  const unique = [...new Set(ids)];
  for (let i = 0; i < unique.length; i += 150) {
    const { data, error } = await admin.from("products").select("*").in("id", unique.slice(i, i + 150));
    if (error) throw new Error(error.message);
    for (const r of data ?? []) out.set(r.id, productFromRow(r));
  }
  return out;
}

/**
 * Explore's market sections, from stored prices only (never the TCG API): singles with the
 * biggest 7-day rise and fall, and booster boxes by price. The release price isn't stored, so
 * boxes carry 7- and 30-day changes. Any failure leaves the sections empty.
 */
/**
 * Best-selling sealed Pokémon: PriceCharting's guide (downloaded nightly, `pricecharting_prices`)
 * gives each product's units sold in the last year, matched to the catalog by TCGplayer id. The
 * most-sold Pokémon rows are read, the sealed ones in our catalog kept, and priced from our own
 * stored prices. No TCG API calls. Empty when the guide isn't synced.
 */
async function bestSellingSealed(admin: SupabaseClient<Database>): Promise<ReturnType<typeof pickBestSellers>> {
  const { data: pc, error } = await admin
    .from("pricecharting_prices")
    .select("tcg_id, sales_volume")
    .ilike("console_name", "pokemon%")
    .not("sales_volume", "is", null)
    .not("tcg_id", "is", null)
    .order("sales_volume", { ascending: false })
    .limit(2000);
  if (error) throw new Error(error.message);
  // Several guide rows can share a TCGplayer id: keep the most sold.
  const byTcg = new Map<number, number>();
  for (const r of pc ?? []) {
    if (r.tcg_id === null || !r.sales_volume) continue;
    byTcg.set(Number(r.tcg_id), Math.max(byTcg.get(Number(r.tcg_id)) ?? 0, r.sales_volume));
  }
  if (!byTcg.size) return [];
  const ids = [...byTcg.keys()];
  const rows: ProductRow[] = [];
  for (let i = 0; i < ids.length; i += 300) {
    const { data } = await admin.from("products").select("*").eq("source", "tcgapi").eq("kind", "sealed").in("tcgplayer_id", ids.slice(i, i + 300));
    rows.push(...((data ?? []) as ProductRow[]));
  }
  const products = rows.map(productFromRow);
  const sold = new Map<string, number>();
  for (const r of rows) if (r.tcgplayer_id !== null) sold.set(r.id, byTcg.get(Number(r.tcgplayer_id)) ?? 0);
  // Prices for the most sold only (a few more than shown, for unpriced ones dropping out).
  const top = [...sold.entries()].sort((a, b) => b[1] - a[1]).slice(0, 60).map(([id]) => id);
  if (!top.length) return [];
  const { data: priceRows } = await admin.from("product_prices").select(MOVER_COLUMNS).in("product_id", top);
  return pickBestSellers(products.filter((p) => top.includes(p.id)), (priceRows ?? []) as MoverPriceRow[], sold);
}

export async function exploreMarket(admin: SupabaseClient<Database>): Promise<ExploreMarket> {
  try {
    const moversQuery = (ascending: boolean, minPrice = MOVER_MIN_PRICE, scan = MOVER_SCAN) => {
      const q = admin.from("product_prices").select(MOVER_COLUMNS).gte("market_price", minPrice).not("change_7d_pct", "is", null);
      return (ascending ? q.lt("change_7d_pct", 0) : q.gt("change_7d_pct", 0)).order("change_7d_pct", { ascending }).limit(scan);
    };
    // Today's biggest rises (24 hours), for Card of the day. From $20, so a cheap card's jump doesn't win.
    const dayQuery = () =>
      admin.from("product_prices").select(MOVER_COLUMNS).gte("market_price", MOVER_MIN_PRICE).gt("change_24h_pct", 0).order("change_24h_pct", { ascending: false }).limit(MOVER_SCAN);
    const [upRes, downRes, sealedUpRes, boxRows] = await Promise.all([
      moversQuery(false),
      moversQuery(true),
      moversQuery(false, HOT_SEALED_MIN_PRICE, SEALED_SCAN),
      // Booster boxes and displays; `isBoosterBox` drops bundles and the like that also match.
      selectAll<ProductRow>(
        (from, to) =>
          admin
            .from("products")
            .select("*")
            .eq("source", "tcgapi")
            .eq("kind", "sealed")
            .or("name.ilike.*booster box*,name.ilike.*booster display*,name.ilike.*display box*,product_type.ilike.*booster box*")
            .order("id")
            .range(from, to),
        5000,
      ),
    ]);
    // After the others, so its read never slows them into failing; any failure just leaves it empty.
    const dayRes = await dayQuery();
    // A deeper read of weekly risers for the era rows (modern fills the top of the list, so older
    // sets need a longer look). Also after the others, and also allowed to fail.
    const eraRes = await moversQuery(false, MOVER_MIN_PRICE, 800);
    if (upRes.error) throw new Error(upRes.error.message);
    if (downRes.error) throw new Error(downRes.error.message);
    const up = (upRes.data ?? []) as MoverPriceRow[];
    const down = (downRes.data ?? []) as MoverPriceRow[];
    // Hot sealed is extra: if its read fails, the other sections still show.
    const sealedUp = sealedUpRes.error ? [] : ((sealedUpRes.data ?? []) as MoverPriceRow[]);
    // Today's movers are extra too.
    const dayUp = dayRes.error ? [] : ((dayRes.data ?? []) as MoverPriceRow[]);
    const eraUp = eraRes.error ? [] : ((eraRes.data ?? []) as MoverPriceRow[]);

    const boxes = boxRows.map(productFromRow).filter(isBoosterBox);
    const boxPrices: MoverPriceRow[] = [];
    for (let i = 0; i < boxes.length; i += 150) {
      const { data } = await admin.from("product_prices").select(MOVER_COLUMNS).in("product_id", boxes.slice(i, i + 150).map((b) => b.id));
      boxPrices.push(...((data ?? []) as MoverPriceRow[]));
    }

    const products = await productsById(admin, [...up, ...down, ...sealedUp, ...dayUp, ...eraUp].map((r) => r.product_id));
    // A few extra each, so the lists stay full after the checks below drop the doubtful ones.
    const trendingPicked = pickMovers(up, products, "up", { limit: 20 });
    const dropsPicked = pickMovers(down, products, "down", { limit: 20 });
    const hotSealedRaw = pickMovers(sealedUp, products, "up", { kind: "sealed", minPrice: HOT_SEALED_MIN_PRICE });
    const todayPicked = pickMovers(dayUp, products, "up", { by: "24h", limit: 10 });
    // Each era's top risers, by its set's release date.
    const released = await releaseDates(admin, eraUp.map((r) => products.get(r.product_id)?.setId ?? null));
    const eraFor = (r: MoverPriceRow): Era | null => {
      const setId = products.get(r.product_id)?.setId;
      return setId ? eraOf(released.get(setId)) : null;
    };
    const erasPicked: Record<Era, ReturnType<typeof pickMovers>> = {
      modern: pickMovers(eraUp.filter((r) => eraFor(r) === "modern"), products, "up", { limit: 16 }),
      midEra: pickMovers(eraUp.filter((r) => eraFor(r) === "midEra"), products, "up", { limit: 16 }),
      vintage: pickMovers(eraUp.filter((r) => eraFor(r) === "vintage"), products, "up", { limit: 16 }),
    };

    // Steadier risers: a weekly move counts only if it had already shown by yesterday (not one
    // odd sale today), judged from our own daily prices.
    const days = await priceDaysFor(admin, [...trendingPicked, ...dropsPicked, ...erasPicked.modern, ...erasPicked.midEra, ...erasPicked.vintage]);
    const today = new Date().toISOString().slice(0, 10);
    const held = (direction: "up" | "down") => (m: ReturnType<typeof pickMovers>[number]) => moveHeld(days.get(`${m.product.id}|${m.printing ?? ""}`) ?? [], today, direction);
    const trendingHeld = trendingPicked.filter(held("up"));
    const erasRaw: Record<Era, ReturnType<typeof pickMovers>> = {
      modern: erasPicked.modern.filter(held("up")).slice(0, 10),
      midEra: erasPicked.midEra.filter(held("up")).slice(0, 10),
      vintage: erasPicked.vintage.filter(held("up")).slice(0, 10),
    };
    const dropsRaw = dropsPicked.filter(held("down")).slice(0, MOVERS_LIMIT);
    // The top spots (Card of the day, Heating up's first cards) also have to agree with eBay's
    // recent sales, checked for the first few only (a paid lookup, kept a day per card).
    const todayRaw = (await backedBySalesFirst(todayPicked, 6)).slice(0, 5);
    const trendingRaw = [...(await backedBySalesFirst(trendingHeld.slice(0, 6), 6)), ...trendingHeld.slice(6)].slice(0, MOVERS_LIMIT);
    const boxesRaw = pickBoosterBoxes(boxes, boxPrices);
    // Last and allowed to fail (an empty list hides the row).
    const sellersRaw = await bestSellingSealed(admin).catch((e) => {
      console.error("best sellers", e);
      return [] as ReturnType<typeof pickBestSellers>;
    });
    const brands = await brandNames(admin, [...trendingRaw, ...todayRaw, ...erasRaw.modern, ...erasRaw.midEra, ...erasRaw.vintage, ...dropsRaw, ...hotSealedRaw, ...boxesRaw, ...sellersRaw].map((m) => m.product.setId));
    const named = <T extends { product: Product; gameName?: string | null }>(m: T): T => ({ ...m, gameName: m.product.setId ? (brands.get(m.product.setId) ?? null) : null });
    return {
      trending: trendingRaw.map(named),
      today: todayRaw.map(named),
      eras: { modern: erasRaw.modern.map(named), midEra: erasRaw.midEra.map(named), vintage: erasRaw.vintage.map(named) },
      drops: dropsRaw.map(named), hotSealed: hotSealedRaw.map(named), boosterBoxes: boxesRaw.map(named),
      bestSellers: sellersRaw.map(named) };
  } catch (e) {
    console.error("explore market", e);
    return EMPTY_MARKET;
  }
}
