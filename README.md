# shop-monitor

## Achaea shop inventory movement monitor

Mudlet package built with Muddler for deterministic stock movement tracking in Achaea shops.

### What it does

- Tracks stock movement only (sold/restocked deltas)
- Uses GMCP room name as the shop identity (`gmcp.Room.Info.name`)
- Keys item identity as `normalized_description|price`
- Persists state to `shop-monitor.json` in `getMudletHomeDir()`
- Provides movement analysis reports (no revenue calculations)

### Command

- `shop report` - prints the current shop report in the main window.
- `shop reconcile "<old description>" <old price> "<new description>" <new price>` - merges old-key history into a new-key item in the current shop.
- After each detected shop list, the monitor prints a short snapshot summary of added and changed items.

### Trigger flow

1. Shop list header starts a snapshot buffer.
2. Item lines are parsed as `<id> <description> <stock> <price>gp` (supports optional `ea`).
3. Wrapped continuation lines like `(Walk on Water)` are appended to the previous item description.
4. Snapshot finalizes after output quiets, applies stock deltas, then persists JSON.

### Tests (Busted)

Pure logic tests are in [spec/shop_monitor_spec.lua](spec/shop_monitor_spec.lua) and cover:

- delta logic (increase, decrease, unchanged, disappearance)
- normalization (lowercase, trim, whitespace collapse)
- analysis (top movers, restock leaders, turnover, dead stock)
