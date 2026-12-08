package storage

import (
	"context"
	"testing"
)

func TestAssetsListAndBySymbol(t *testing.T) {
	ctx := context.Background()
	pool := testPool(t)
	if _, err := Migrate(ctx, pool); err != nil {
		t.Fatalf("migrate: %v", err)
	}

	assets := NewAssets(pool)
	list, err := assets.List(ctx)
	if err != nil {
		t.Fatalf("list: %v", err)
	}
	if len(list) != 39 {
		t.Fatalf("assets = %d, want the active catalog of 39", len(list))
	}
	// Сначала криптовалюты, затем фиат, внутри типа — по символу.
	for i := 1; i < len(list); i++ {
		prev, cur := list[i-1], list[i]
		if prev.Type > cur.Type || prev.Type == cur.Type && prev.Symbol >= cur.Symbol {
			t.Fatalf("order broken at %s/%s after %s/%s", cur.Type, cur.Symbol, prev.Type, prev.Symbol)
		}
	}

	btc, err := assets.BySymbol(ctx, "BTC")
	if err != nil {
		t.Fatalf("by symbol: %v", err)
	}
	if btc.Type != "crypto" || !btc.SupportsRealtime || btc.ResolutionSeconds != 60 {
		t.Errorf("BTC = %+v, want a realtime crypto asset with minute candles", btc)
	}
	if !btc.Active {
		t.Error("BTC must be active")
	}

	// Неактивный актив скрыт из каталога, но находится по символу,
	// чтобы прежние пары с ним продолжали открываться.
	for _, asset := range list {
		if asset.Symbol == "TON" {
			t.Error("retired TON must not be listed in the catalog")
		}
	}
	ton, err := assets.BySymbol(ctx, "TON")
	if err != nil {
		t.Fatalf("by symbol TON: %v", err)
	}
	if ton.Active {
		t.Error("TON must be reported as inactive")
	}

	if _, err := assets.BySymbol(ctx, "XXX"); err != ErrAssetNotFound {
		t.Errorf("unknown symbol: err = %v, want ErrAssetNotFound", err)
	}
}
