---@diagnostic disable: undefined-global
dofile("src/scripts/shop-monitor/shop_monitor.lua")

local monitor = keneanung.shopMonitor

local function item_key(description, price)
  return monitor.normalization.itemKey(description, price)
end

local function assert_equal(expected, actual)
  assert(expected == actual, string.format("expected %s, got %s", tostring(expected), tostring(actual)))
end

describe("shop monitor normalization", function()
  it("normalizes to lowercase", function()
    assert_equal("an elixir of health", monitor.normalization.normalizeDescription("An Elixir of Health"))
  end)

  it("trims leading and trailing whitespace", function()
    assert_equal("an elixir of mana", monitor.normalization.normalizeDescription("   an elixir of mana   "))
  end)

  it("collapses internal whitespace", function()
    assert_equal("a scroll of water walking", monitor.normalization.normalizeDescription("a   scroll   of   water  walking"))
  end)

  it("extracts id word prefix", function()
    assert_equal("dress", monitor.normalization.idWord("dress12345"))
    assert_equal("tun", monitor.normalization.idWord("tun130182"))
  end)
end)

describe("shop monitor delta logic", function()
  before_each(function()
    monitor.state = {}
  end)

  it("increments restock when stock increases", function()
    local shop = "Umbral Outpost"
    local key = item_key("an elixir of health", 100)

    monitor.delta.applyShopSnapshot(shop, {
      [key] = { description = "an elixir of health", price = 100, stock = 10 }
    }, 1000, monitor.state)

    monitor.delta.applyShopSnapshot(shop, {
      [key] = { description = "an elixir of health", price = 100, stock = 13 }
    }, 1001, monitor.state)

    local item = monitor.state[shop].items[key]
    assert_equal(3, item.total_restocked)
    assert_equal(0, item.total_sold)
  end)

  it("increments sold when stock decreases", function()
    local shop = "Umbral Outpost"
    local key = item_key("an elixir of immunity", 100)

    monitor.delta.applyShopSnapshot(shop, {
      [key] = { description = "an elixir of immunity", price = 100, stock = 9 }
    }, 2000, monitor.state)

    monitor.delta.applyShopSnapshot(shop, {
      [key] = { description = "an elixir of immunity", price = 100, stock = 4 }
    }, 2001, monitor.state)

    local item = monitor.state[shop].items[key]
    assert_equal(5, item.total_sold)
    assert_equal(0, item.total_restocked)
  end)

  it("does nothing when stock is unchanged", function()
    local shop = "Umbral Outpost"
    local key = item_key("an epidermal salve", 100)

    monitor.delta.applyShopSnapshot(shop, {
      [key] = { description = "an epidermal salve", price = 100, stock = 7 }
    }, 3000, monitor.state)

    monitor.delta.applyShopSnapshot(shop, {
      [key] = { description = "an epidermal salve", price = 100, stock = 7 }
    }, 3001, monitor.state)

    local item = monitor.state[shop].items[key]
    assert_equal(0, item.total_sold)
    assert_equal(0, item.total_restocked)
  end)

  it("treats disappearance as stock zero", function()
    local shop = "Umbral Outpost"
    local key = item_key("the venom kalmia", 300)

    monitor.delta.applyShopSnapshot(shop, {
      [key] = { description = "the venom kalmia", price = 300, stock = 6 }
    }, 4000, monitor.state)

    monitor.delta.applyShopSnapshot(shop, {}, 4001, monitor.state)

    local item = monitor.state[shop].items[key]
    assert_equal(0, item.current_stock)
    assert_equal(6, item.total_sold)
  end)

  it("returns added summary entries for new items", function()
    local shop = "Umbral Outpost"
    local key = item_key("magnesium chips", 25)
    local summary = {}

    monitor.delta.applyShopSnapshot(shop, {
      [key] = {
        description = "magnesium chips",
        price = 25,
        stock = 9875,
      }
    }, 5000, monitor.state, summary)

    assert_equal(1, #summary.added)
    assert_equal(0, #summary.changed)
    assert_equal("magnesium chips", summary.added[1].description)
    assert_equal(25, summary.added[1].price)
    assert_equal(9875, summary.added[1].stock)
  end)

  it("returns changed summary entries when stock changes", function()
    local shop = "Umbral Outpost"
    local key = item_key("magnesium chips", 25)

    monitor.delta.applyShopSnapshot(shop, {
      [key] = {
        description = "magnesium chips",
        price = 25,
        stock = 9875,
      }
    }, 6000, monitor.state)

    local summary = {}
    monitor.delta.applyShopSnapshot(shop, {
      [key] = {
        description = "magnesium chips",
        price = 25,
        stock = 9000,
      }
    }, 6001, monitor.state, summary)

    assert_equal(0, #summary.added)
    assert_equal(1, #summary.changed)
    assert_equal("magnesium chips", summary.changed[1].description)
    assert_equal(25, summary.changed[1].price)
    assert_equal(9875, summary.changed[1].stock_prev)
    assert_equal(9000, summary.changed[1].stock_now)
    assert_equal(875, summary.changed[1].sold_delta)
    assert_equal(0, summary.changed[1].restock_delta)
  end)

  it("returns removed summary entries when known items are missing", function()
    local shop = "Umbral Outpost"
    local keepKey = item_key("an elixir of mana", 100)
    local missingKey = item_key("blue chalk", 200)

    monitor.delta.applyShopSnapshot(shop, {
      [keepKey] = {
        description = "an elixir of mana",
        price = 100,
        stock = 27,
      },
      [missingKey] = {
        description = "blue chalk",
        price = 200,
        stock = 50,
      },
    }, 7000, monitor.state)

    local summary = {}
    monitor.delta.applyShopSnapshot(shop, {
      [keepKey] = {
        description = "an elixir of mana",
        price = 100,
        stock = 27,
      },
    }, 7001, monitor.state, summary)

    assert_equal(0, #summary.added)
    assert_equal(0, #summary.changed)
    assert_equal(1, #summary.removed)
    assert_equal("blue chalk", summary.removed[1].description)
    assert_equal(50, summary.removed[1].stock_prev)
    assert_equal(50, summary.removed[1].sold_delta)
  end)

  it("flags likely partial snapshots via guard", function()
    local shop = "Umbral Outpost"
    local seed = {}

    for index = 1, 20 do
      local description = string.format("item %d", index)
      local key = item_key(description, 100)
      seed[key] = {
        description = description,
        price = 100,
        stock = 10,
      }
    end

    monitor.delta.applyShopSnapshot(shop, seed, 8000, monitor.state)

    local partial = {
      [item_key("item 1", 100)] = {
        description = "item 1",
        price = 100,
        stock = 10,
      },
      [item_key("item 2", 100)] = {
        description = "item 2",
        price = 100,
        stock = 10,
      },
    }

    local guard = monitor.delta.snapshotGuard(shop, partial, monitor.state)
    assert_equal(false, guard.ok)
    assert_equal("likely-partial", guard.reason)
  end)
end)

describe("shop monitor analysis", function()
  before_each(function()
    monitor.state = {
      ["Umbral Outpost"] = {
        scan_count = 14,
        items = {
          [item_key("silver-threaded field tunic", 500)] = {
            description = "silver-threaded field tunic",
            price = 500,
            current_stock = 4,
            total_sold = 5,
            total_restocked = 4,
            observations = 14,
          },
          [item_key("an elixir of mana", 100)] = {
            description = "an elixir of mana",
            price = 100,
            current_stock = 27,
            total_sold = 2,
            total_restocked = 3,
            observations = 14,
          },
          [item_key("blue chalk", 200)] = {
            description = "blue chalk",
            price = 200,
            current_stock = 50,
            total_sold = 0,
            total_restocked = 0,
            observations = 14,
          },
        }
      }
    }
  end)

  it("sorts top movers by total sold desc", function()
    local movers = monitor.analysis.topMovers("Umbral Outpost", 2)
    assert_equal("silver-threaded field tunic", movers[1].description)
    assert_equal("an elixir of mana", movers[2].description)
  end)

  it("sorts restock leaders by total restocked desc", function()
    local leaders = monitor.analysis.restockLeaders("Umbral Outpost", 2)
    assert_equal("silver-threaded field tunic", leaders[1].description)
    assert_equal("an elixir of mana", leaders[2].description)
  end)

  it("calculates turnover", function()
    local value = monitor.analysis.turnover({ total_sold = 5, current_stock = 5 })
    assert_equal(0.5, value)
  end)

  it("finds dead stock by observation threshold", function()
    local dead = monitor.analysis.deadStock("Umbral Outpost", 10)
    assert_equal(1, #dead)
    assert_equal("blue chalk", dead[1].description)
  end)
end)

describe("shop monitor categorization", function()
  before_each(function()
    monitor.state = {
      ["Umbral Outpost"] = {
        scan_count = 9,
        items = {
          [item_key("a black and crimson combat dress", 800)] = {
            id = "dress497759",
            id_word = "dress",
            description = "a black and crimson combat dress",
            price = 800,
            current_stock = 3,
            total_sold = 7,
            total_restocked = 2,
            observations = 9,
          },
          [item_key("an elixir of mana", 100)] = {
            id = "tun325947",
            id_word = "tun",
            description = "an elixir of mana",
            price = 100,
            current_stock = 27,
            total_sold = 4,
            total_restocked = 4,
            observations = 9,
          },
          [item_key("blue chalk", 200)] = {
            id = "chalk537301",
            id_word = "chalk",
            description = "blue chalk",
            price = 200,
            current_stock = 50,
            total_sold = 1,
            total_restocked = 0,
            observations = 9,
          },
        }
      }
    }
  end)

  it("maps id words to multiple categories", function()
    local ok = monitor.categorization.setCategory("dress", "clothing", monitor.state)
    monitor.categorization.setCategory("dress", "fashion", monitor.state)
    assert_equal(true, ok)

    local categories = monitor.categorization.categoriesForIdWord("dress", monitor.state)
    assert_equal(2, #categories)
    assert_equal("clothing", categories[1])
    assert_equal("fashion", categories[2])
  end)

  it("filters movers by any assigned category", function()
    monitor.categorization.setCategory("dress", "clothing", monitor.state)
    monitor.categorization.setCategory("dress", "fashion", monitor.state)
    monitor.categorization.setCategory("tun", "consumable", monitor.state)

    local movers = monitor.analysis.topMovers("Umbral Outpost", 5, "clothing")
    assert_equal(1, #movers)
    assert_equal("a black and crimson combat dress", movers[1].description)

    local fashionMovers = monitor.analysis.topMovers("Umbral Outpost", 5, "fashion")
    assert_equal(1, #fashionMovers)
    assert_equal("a black and crimson combat dress", fashionMovers[1].description)
  end)

  it("includes category filter in report output", function()
    monitor.categorization.setCategory("dress", "clothing", monitor.state)
    monitor.categorization.setCategory("tun", "consumable", monitor.state)

    local report = monitor.analysis.report("Umbral Outpost", "clothing")
    assert(report:find("Category filter: clothing", 1, true) ~= nil)
    assert(report:find("a black and crimson combat dress", 1, true) ~= nil)
    assert(report:find("an elixir of mana", 1, true) == nil)
  end)

  it("lists available categories", function()
    monitor.categorization.setCategory("dress", "clothing", monitor.state)
    monitor.categorization.setCategory("dress", "fashion", monitor.state)
    monitor.categorization.setCategory("tunic", "clothing", monitor.state)
    monitor.categorization.setCategory("tun", "consumable", monitor.state)

    local categories = monitor.categorization.listCategories(monitor.state)
    assert_equal(3, #categories)
    assert_equal("clothing", categories[1])
    assert_equal("consumable", categories[2])
    assert_equal("fashion", categories[3])
  end)

  it("lists uncategorized id words", function()
    monitor.categorization.setCategory("dress", "clothing", monitor.state)

    local idWords = monitor.categorization.listUncategorizedIdWords(monitor.state)
    assert_equal(2, #idWords)
    assert_equal("chalk", idWords[1])
    assert_equal("tun", idWords[2])
  end)

  it("omits fully categorized id words", function()
    monitor.categorization.setCategory("dress", "clothing", monitor.state)
    monitor.categorization.setCategory("tun", "consumable", monitor.state)
    monitor.categorization.setCategory("chalk", "art", monitor.state)

    local idWords = monitor.categorization.listUncategorizedIdWords(monitor.state)
    assert_equal(0, #idWords)
  end)

  it("removes id word from a category", function()
    monitor.categorization.setCategory("dress", "clothing", monitor.state)
    monitor.categorization.setCategory("dress", "fashion", monitor.state)

    local removed = monitor.categorization.removeCategory("dress", "fashion", monitor.state)
    assert_equal(true, removed)

    local categories = monitor.categorization.categoriesForIdWord("dress", monitor.state)
    assert_equal(1, #categories)
    assert_equal("clothing", categories[1])
  end)

  it("lists id words in a category", function()
    monitor.categorization.setCategory("dress", "clothing", monitor.state)
    monitor.categorization.setCategory("tun", "consumable", monitor.state)
    monitor.categorization.setCategory("chalk", "art", monitor.state)
    monitor.categorization.setCategory("chalk", "consumable", monitor.state)

    local idWords = monitor.categorization.listIdWordsInCategory("consumable", monitor.state)
    assert_equal(2, #idWords)
    assert_equal("chalk", idWords[1])
    assert_equal("tun", idWords[2])
  end)
end)

describe("shop monitor reconcile", function()
  before_each(function()
    monitor.state = {
      ["Umbral Outpost"] = {
        scan_count = 9,
        items = {
          [item_key("magnesium chips", 25)] = {
            description = "magnesium chips",
            price = 25,
            current_stock = 0,
            total_sold = 9875,
            total_restocked = 0,
            observations = 4,
            first_seen = 1000,
            last_seen = 1400,
          },
          [item_key("magnesium chips", 26)] = {
            description = "magnesium chips",
            price = 26,
            current_stock = 9875,
            total_sold = 2,
            total_restocked = 3,
            observations = 5,
            first_seen = 1500,
            last_seen = 1900,
          },
        }
      }
    }
  end)

  it("merges old entry history into new entry", function()
    monitor.persistence.save = function()
      return true
    end

    local ok = monitor.runtime.reconcileItem("Umbral Outpost", "magnesium chips", 25, "magnesium chips", 26)
    assert_equal(true, ok)

    local oldItem = monitor.state["Umbral Outpost"].items[item_key("magnesium chips", 25)]
    local newItem = monitor.state["Umbral Outpost"].items[item_key("magnesium chips", 26)]

    assert_equal(nil, oldItem)
    assert_equal(9875, newItem.current_stock)
    assert_equal(9877, newItem.total_sold)
    assert_equal(3, newItem.total_restocked)
    assert_equal(9, newItem.observations)
    assert_equal(1000, newItem.first_seen)
    assert_equal(1900, newItem.last_seen)
  end)

  it("fails when old key is missing", function()
    monitor.persistence.save = function()
      return true
    end

    local ok = monitor.runtime.reconcileItem("Umbral Outpost", "missing item", 25, "magnesium chips", 26)
    assert_equal(false, ok)
  end)
end)
