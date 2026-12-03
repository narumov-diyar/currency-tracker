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
	if len(list) != 40 {
		t.Fatalf("assets = %d, want the whole catalog of 40", len(list))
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
	if _, err := assets.BySymbol(ctx, "XXX"); err != ErrAssetNotFound {
		t.Errorf("unknown symbol: err = %v, want ErrAssetNotFound", err)
	}
}
