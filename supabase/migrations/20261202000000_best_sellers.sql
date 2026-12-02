-- Best-selling sealed on Home: the most-sold rows of PriceCharting's guide are matched to the
-- catalog by TCGplayer id. Both lookups get an index so Home's market read stays quick.
create index if not exists products_tcgplayer_id_idx on products (tcgplayer_id);
create index if not exists pricecharting_prices_sales_idx on pricecharting_prices (sales_volume desc nulls last);
