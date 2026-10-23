---@diagnostic disable: undefined-global
keneanung = keneanung or {}
keneanung.shopMonitor = keneanung.shopMonitor or {}

local monitor = keneanung.shopMonitor

monitor.state = monitor.state or {}
monitor.snapshot = monitor.snapshot or {}
monitor.delta = monitor.delta or {}
monitor.normalization = monitor.normalization or {}
monitor.persistence = monitor.persistence or {}
monitor.analysis = monitor.analysis or {}
monitor.runtime = monitor.runtime or {}
monitor.categorization = monitor.categorization or {}

local normalization = monitor.normalization
local snapshot = monitor.snapshot
local delta = monitor.delta
local persistence = monitor.persistence
local analysis = monitor.analysis
local runtime = monitor.runtime
local categorization = monitor.categorization

function normalization.trim(value)
  if value == nil then
    return ""
  end

  local text = tostring(value)
  text = text:gsub("^%s+", "")
  text = text:gsub("%s+$", "")
  return text
end

function normalization.normalizeDescription(description)
  local normalized = normalization.trim(description):lower()
  normalized = normalized:gsub("%s+", " ")
  return normalized
end

function normalization.itemKey(description, price)
  local normalizedDescription = normalization.normalizeDescription(description)
  local normalizedPrice = tonumber(price) or 0
  return normalizedDescription .. "|" .. tostring(normalizedPrice)
end

function normalization.idWord(itemId)
  local normalizedId = normalization.trim(itemId):lower()
  local word = normalizedId:match("^([%a_]+)")
  return word
end

function categorization.ensureMeta(state)
  local targetState = state or monitor.state
  targetState.__meta = targetState.__meta or {}
  targetState.__meta.id_word_categories = targetState.__meta.id_word_categories or {}
  return targetState.__meta
end

function categorization.getMap(state)
  local meta = categorization.ensureMeta(state)
  local map = meta.id_word_categories

  for idWord, categories in pairs(map) do
    local normalizedWord = normalization.trim(idWord):lower()
    local normalizedSet = {}

    if type(categories) == "string" then
      local normalizedCategory = normalization.trim(categories):lower()
      if normalizedCategory ~= "" then
        normalizedSet[normalizedCategory] = true
      end
    elseif type(categories) == "table" then
      for category, enabled in pairs(categories) do
        if type(category) == "number" then
          local normalizedCategory = normalization.trim(enabled):lower()
          if normalizedCategory ~= "" then
            normalizedSet[normalizedCategory] = true
          end
        elseif enabled then
          local normalizedCategory = normalization.trim(category):lower()
          if normalizedCategory ~= "" then
            normalizedSet[normalizedCategory] = true
          end
        end
      end
    end

    map[idWord] = nil
    if normalizedWord ~= "" then
      map[normalizedWord] = normalizedSet
    end
  end

  return map
end

function categorization.setCategory(idWord, category, state)
  local normalizedWord = normalization.trim(idWord):lower()
  local normalizedCategory = normalization.trim(category):lower()
  if normalizedWord == "" or normalizedCategory == "" then
    return false
  end

  local map = categorization.getMap(state)
  local categorySet = map[normalizedWord] or {}
  categorySet[normalizedCategory] = true
  map[normalizedWord] = categorySet
  return true
end

function categorization.removeCategory(idWord, category, state)
  local normalizedWord = normalization.trim(idWord):lower()
  local normalizedCategory = normalization.trim(category):lower()
  if normalizedWord == "" or normalizedCategory == "" then
    return false
  end

  local map = categorization.getMap(state)
  local categorySet = map[normalizedWord]
  if type(categorySet) ~= "table" then
    return false
  end

  if not categorySet[normalizedCategory] then
    return false
  end

  categorySet[normalizedCategory] = nil
  if next(categorySet) == nil then
    map[normalizedWord] = nil
  else
    map[normalizedWord] = categorySet
  end

  return true
end

function categorization.categoriesForIdWord(idWord, state)
  local normalizedWord = normalization.trim(idWord):lower()
  if normalizedWord == "" then
    return {}
  end

  local map = categorization.getMap(state)
  local categorySet = map[normalizedWord]
  local result = {}

  if type(categorySet) ~= "table" then
    return result
  end

  for category, enabled in pairs(categorySet) do
    if enabled then
      result[#result + 1] = category
    end
  end

  table.sort(result)
  return result
end

function categorization.categoryForIdWord(idWord, state)
  local categories = categorization.categoriesForIdWord(idWord, state)
  return categories[1]
end

function categorization.hasCategory(idWord, category, state)
  local normalizedCategory = normalization.trim(category):lower()
  if normalizedCategory == "" then
    return false
  end

  local normalizedWord = normalization.trim(idWord):lower()
  if normalizedWord == "" then
    return false
  end

  local map = categorization.getMap(state)
  local categorySet = map[normalizedWord]
  if type(categorySet) ~= "table" then
    return false
  end

  return categorySet[normalizedCategory] == true
end

function categorization.listCategories(state)
  local map = categorization.getMap(state)
  local seen = {}
  local result = {}

  for _, categories in pairs(map) do
    if type(categories) == "table" then
      for category, enabled in pairs(categories) do
        if enabled and not seen[category] then
          seen[category] = true
          result[#result + 1] = category
        end
      end
    end
  end

  table.sort(result)
  return result
end

function categorization.listUncategorizedIdWords(state)
  local targetState = state or monitor.state
  local map = categorization.getMap(targetState)
  local seen = {}
  local result = {}

  for shopName, shop in pairs(targetState) do
    if shopName ~= "__meta" and type(shop) == "table" and type(shop.items) == "table" then
      for _, item in pairs(shop.items) do
        local idWord = normalization.trim(item and item.id_word):lower()
        local categorySet = map[idWord]
        local isCategorized = type(categorySet) == "table" and next(categorySet) ~= nil
        if idWord ~= "" and not isCategorized and not seen[idWord] then
          seen[idWord] = true
          result[#result + 1] = idWord
        end
      end
    end
  end

  table.sort(result)
  return result
end

function categorization.listIdWordsInCategory(category, state)
  local normalizedCategory = normalization.trim(category):lower()
  if normalizedCategory == "" then
    return {}
  end

  local map = categorization.getMap(state)
  local result = {}

  for idWord, categories in pairs(map) do
    if type(categories) == "table" and categories[normalizedCategory] then
      result[#result + 1] = idWord
    end
  end

  table.sort(result)
  return result
end

function snapshot.reset()
  snapshot.active = false
  snapshot.items = {}
  snapshot.last_item_key = nil
end

function snapshot.parseItemLine(line)
  if type(line) ~= "string" then
    return nil
  end

  local itemId, description, stock, price, suffix = line:match("^%s*(%S+)%s+(.+)%s+(%d+)%s+(%d+)gp%s*([%a]*)%s*$")
  if not itemId then
    return nil
  end

  if suffix ~= "" and suffix ~= "ea" then
    return nil
  end

  return {
    id = itemId,
    id_word = normalization.idWord(itemId),
    description = normalization.trim(description),
    stock = tonumber(stock) or 0,
    price = tonumber(price) or 0,
  }
end

function snapshot.addParsedItem(item)
  if type(item) ~= "table" then
    return nil
  end

  local key = normalization.itemKey(item.description, item.price)
  snapshot.items[key] = {
    id = item.id,
    id_word = item.id_word,
    description = normalization.trim(item.description),
    price = tonumber(item.price) or 0,
    stock = tonumber(item.stock) or 0,
  }
  snapshot.last_item_key = key
  return key
end

function snapshot.appendContinuation(line)
  if not snapshot.last_item_key then
    return
  end

  local previous = snapshot.items[snapshot.last_item_key]
  if not previous then
    return
  end

  local continuation = normalization.trim(line)
  if continuation == "" then
    return
  end

  local updatedDescription = normalization.trim(previous.description .. " " .. continuation)
  local newKey = normalization.itemKey(updatedDescription, previous.price)

  snapshot.items[snapshot.last_item_key] = nil
  previous.description = updatedDescription
  snapshot.items[newKey] = previous
  snapshot.last_item_key = newKey
end

function snapshot.isWrappedDescriptionLine(line)
  if type(line) ~= "string" then
    return false
  end

  if snapshot.parseItemLine(line) then
    return false
  end

  return line:match("^%s+%b()%s*$") ~= nil
end

function delta.newSummary()
  return {
    added = {},
    changed = {},
    removed = {},
  }
end

function delta.pushAdded(summary, item, stockNow)
  if type(summary) ~= "table" or type(summary.added) ~= "table" then
    return
  end

  summary.added[#summary.added + 1] = {
    description = item.description or "",
    price = tonumber(item.price) or 0,
    stock = tonumber(stockNow) or 0,
  }
end

function delta.pushChanged(summary, item, stockPrev, stockNow)
  if type(summary) ~= "table" or type(summary.changed) ~= "table" then
    return
  end

  local previousStock = tonumber(stockPrev) or 0
  local currentStock = tonumber(stockNow) or 0
  local soldDelta = 0
  local restockDelta = 0

  if currentStock > previousStock then
    restockDelta = currentStock - previousStock
  elseif currentStock < previousStock then
    soldDelta = previousStock - currentStock
  else
    return
  end

  summary.changed[#summary.changed + 1] = {
    description = item.description or "",
    price = tonumber(item.price) or 0,
    stock_prev = previousStock,
    stock_now = currentStock,
    sold_delta = soldDelta,
    restock_delta = restockDelta,
  }
end

function delta.pushRemoved(summary, item, stockPrev)
  if type(summary) ~= "table" or type(summary.removed) ~= "table" then
    return
  end

  local previousStock = tonumber(stockPrev) or 0
  if previousStock <= 0 then
    return
  end

  summary.removed[#summary.removed + 1] = {
    description = item.description or "",
    price = tonumber(item.price) or 0,
    stock_prev = previousStock,
    stock_now = 0,
    sold_delta = previousStock,
    restock_delta = 0,
  }
end

function delta.snapshotSummary(shopName, snapshotItems, state)
  if type(shopName) ~= "string" or normalization.trim(shopName) == "" then
    return delta.newSummary()
  end

  if type(snapshotItems) ~= "table" then
    return delta.newSummary()
  end

  local database = state or monitor.state
  local shopState = database[shopName]
  if type(shopState) ~= "table" or type(shopState.items) ~= "table" then
    local summary = delta.newSummary()
    for _, observedItem in pairs(snapshotItems) do
      local stockNow = tonumber(observedItem.stock) or 0
      delta.pushAdded(summary, observedItem, stockNow)
    end
    return summary
  end

  local summary = delta.newSummary()
  local seen = {}

  for key, observedItem in pairs(snapshotItems) do
    local existing = shopState.items[key]
    local stockNow = tonumber(observedItem.stock) or 0

    if existing then
      local stockPrev = tonumber(existing.current_stock) or 0
      delta.pushChanged(summary, observedItem, stockPrev, stockNow)
    else
      delta.pushAdded(summary, observedItem, stockNow)
    end

    seen[key] = true
  end

  for key, existingItem in pairs(shopState.items) do
    if not seen[key] then
      local stockPrev = tonumber(existingItem.current_stock) or 0
      delta.pushRemoved(summary, existingItem, stockPrev)
    end
  end

  return summary
end

function delta.snapshotGuard(shopName, snapshotItems, state)
  if type(shopName) ~= "string" or normalization.trim(shopName) == "" then
    return { ok = false, reason = "invalid-shop", observed = 0, known = 0, missing = 0 }
  end

  if type(snapshotItems) ~= "table" then
    return { ok = false, reason = "invalid-snapshot", observed = 0, known = 0, missing = 0 }
  end

  local database = state or monitor.state
  local shopState = database[shopName]
  if type(shopState) ~= "table" or type(shopState.items) ~= "table" then
    local observed = 0
    for _ in pairs(snapshotItems) do
      observed = observed + 1
    end
    return { ok = true, reason = nil, observed = observed, known = 0, missing = 0 }
  end

  local observed = 0
  local seen = {}
  for key in pairs(snapshotItems) do
    observed = observed + 1
    seen[key] = true
  end

  local known = 0
  local missing = 0
  for key in pairs(shopState.items) do
    known = known + 1
    if not seen[key] then
      missing = missing + 1
    end
  end

  if known > 0 and observed == 0 then
    return {
      ok = false,
      reason = "empty-snapshot",
      observed = observed,
      known = known,
      missing = missing,
    }
  end

  local likelyPartial = known >= 10 and missing >= math.max(10, observed * 3)
  if likelyPartial then
    return {
      ok = false,
      reason = "likely-partial",
      observed = observed,
      known = known,
      missing = missing,
    }
  end

  return {
    ok = true,
    reason = nil,
    observed = observed,
    known = known,
    missing = missing,
  }
end

function delta.applyShopSnapshot(shopName, snapshotItems, nowTimestamp, state, outSummary)
  if type(shopName) ~= "string" or normalization.trim(shopName) == "" then
    return false
  end

  if type(snapshotItems) ~= "table" then
    return false
  end

  local summary = delta.snapshotSummary(shopName, snapshotItems, state)

  local database = state or monitor.state
  local timestamp = tonumber(nowTimestamp) or os.time()

  database[shopName] = database[shopName] or { items = {}, scan_count = 0 }
  local shopState = database[shopName]
  shopState.items = shopState.items or {}
  shopState.scan_count = (shopState.scan_count or 0) + 1

  local seen = {}

  for key, observedItem in pairs(snapshotItems) do
    local previous = shopState.items[key]

    local stockNow = tonumber(observedItem.stock) or 0

    if previous then
      local stockPrev = tonumber(previous.current_stock) or 0
      local soldDelta = 0
      local restockDelta = 0

      if stockNow > stockPrev then
        restockDelta = stockNow - stockPrev
      elseif stockNow < stockPrev then
        soldDelta = stockPrev - stockNow
      end

      previous.description = observedItem.description or previous.description or ""
      previous.id = observedItem.id or previous.id
      previous.id_word = observedItem.id_word or previous.id_word
      previous.categories = categorization.categoriesForIdWord(previous.id_word)
      previous.category = categorization.categoryForIdWord(previous.id_word)
      previous.price = tonumber(observedItem.price) or previous.price or 0
      previous.current_stock = stockNow
      previous.total_sold = (tonumber(previous.total_sold) or 0) + soldDelta
      previous.total_restocked = (tonumber(previous.total_restocked) or 0) + restockDelta
      previous.observations = (tonumber(previous.observations) or 0) + 1
      previous.first_seen = previous.first_seen or timestamp
      previous.last_seen = timestamp
    else
      shopState.items[key] = {
        description = observedItem.description or "",
        id = observedItem.id,
        id_word = observedItem.id_word,
        categories = categorization.categoriesForIdWord(observedItem.id_word),
        category = categorization.categoryForIdWord(observedItem.id_word),
        price = tonumber(observedItem.price) or 0,
        current_stock = stockNow,
        total_sold = 0,
        total_restocked = 0,
        observations = 1,
        first_seen = timestamp,
        last_seen = timestamp,
      }
    end

    seen[key] = true
  end

  for key, existingItem in pairs(shopState.items) do
    if not seen[key] then
      local stockPrev = tonumber(existingItem.current_stock) or 0
      existingItem.current_stock = 0
      existingItem.total_sold = (tonumber(existingItem.total_sold) or 0) + stockPrev
      existingItem.total_restocked = tonumber(existingItem.total_restocked) or 0
      existingItem.observations = (tonumber(existingItem.observations) or 0) + 1
      existingItem.first_seen = existingItem.first_seen or timestamp
      existingItem.last_seen = timestamp
    end
  end

  if type(outSummary) == "table" then
    outSummary.added = summary.added
    outSummary.changed = summary.changed
    outSummary.removed = summary.removed
  end

  return true
end

function persistence.filePath()
  local homeDirectory = getMudletHomeDir and getMudletHomeDir()
  if type(homeDirectory) ~= "string" or homeDirectory == "" then
    return "shop-monitor.json"
  end

  return homeDirectory .. "/shop-monitor.json"
end

function persistence.load()
  local path = persistence.filePath()
  local file = io.open(path, "r")
  if not file then
    monitor.state = {}
    return monitor.state
  end

  local content = file:read("*a")
  file:close()

  if not content or content == "" then
    monitor.state = {}
    return monitor.state
  end

  local ok, decoded = pcall(function()
    if not yajl or not yajl.to_value then
      return {}
    end
    return yajl.to_value(content)
  end)

  if not ok or type(decoded) ~= "table" then
    monitor.state = {}
    return monitor.state
  end

  monitor.state = decoded
  categorization.ensureMeta(monitor.state)
  return monitor.state
end

function persistence.save()
  local payload = monitor.state
  local path = persistence.filePath()

  local ok, encoded = pcall(function()
    if not yajl or not yajl.to_string then
      return "{}"
    end
    return yajl.to_string(payload)
  end)

  if not ok or type(encoded) ~= "string" then
    return false
  end

  local file = io.open(path, "w")
  if not file then
    return false
  end

  file:write(encoded)
  file:close()
  return true
end

function analysis.itemMatchesCategory(item, category)
  if category == nil then
    return true
  end

  local normalizedCategory = normalization.trim(category):lower()
  if normalizedCategory == "" then
    return true
  end

  if type(item) ~= "table" then
    return false
  end

  if type(item.categories) == "table" then
    for itemCategory, enabled in pairs(item.categories) do
      if enabled and normalization.trim(itemCategory):lower() == normalizedCategory then
        return true
      end
    end
  end

  local itemCategory = normalization.trim(item.category):lower()
  if itemCategory == "" and item.id_word then
    return categorization.hasCategory(item.id_word, normalizedCategory, monitor.state)
  end

  return itemCategory == normalizedCategory
end

function analysis.topMovers(shopName, limit, category)
  local shop = monitor.state[shopName]
  if not shop or type(shop.items) ~= "table" then
    return {}
  end

  local maxRows = tonumber(limit) or 5
  local rows = {}

  for _, item in pairs(shop.items) do
    if analysis.itemMatchesCategory(item, category) then
      rows[#rows + 1] = item
    end
  end

  table.sort(rows, function(left, right)
    local soldLeft = tonumber(left.total_sold) or 0
    local soldRight = tonumber(right.total_sold) or 0

    if soldLeft == soldRight then
      return (left.description or "") < (right.description or "")
    end

    return soldLeft > soldRight
  end)

  local result = {}
  for index = 1, math.min(maxRows, #rows) do
    result[#result + 1] = rows[index]
  end

  return result
end

function analysis.restockLeaders(shopName, limit)
  local shop = monitor.state[shopName]
  if not shop or type(shop.items) ~= "table" then
    return {}
  end

  local maxRows = tonumber(limit) or 5
  local rows = {}

  for _, item in pairs(shop.items) do
    rows[#rows + 1] = item
  end

  table.sort(rows, function(left, right)
    local restockedLeft = tonumber(left.total_restocked) or 0
    local restockedRight = tonumber(right.total_restocked) or 0

    if restockedLeft == restockedRight then
      return (left.description or "") < (right.description or "")
    end

    return restockedLeft > restockedRight
  end)

  local result = {}
  for index = 1, math.min(maxRows, #rows) do
    result[#result + 1] = rows[index]
  end

  return result
end

function analysis.turnover(item)
  if type(item) ~= "table" then
    return 0
  end

  local totalSold = tonumber(item.total_sold) or 0
  local currentStock = tonumber(item.current_stock) or 0
  local denominator = totalSold + currentStock

  if denominator <= 0 then
    return 0
  end

  return totalSold / denominator
end

function analysis.deadStock(shopName, observationThreshold)
  local shop = monitor.state[shopName]
  if not shop or type(shop.items) ~= "table" then
    return {}
  end

  local threshold = tonumber(observationThreshold) or 1
  local rows = {}

  for _, item in pairs(shop.items) do
    local sold = tonumber(item.total_sold) or 0
    local observations = tonumber(item.observations) or 0
    if sold == 0 and observations >= threshold then
      rows[#rows + 1] = item
    end
  end

  table.sort(rows, function(left, right)
    return (left.description or "") < (right.description or "")
  end)

  return rows
end

function analysis.report(shopName, category)
  local shop = monitor.state[shopName]
  if not shop then
    return "No data for current shop."
  end

  local normalizedCategory = normalization.trim(category):lower()
  local hasCategoryFilter = normalizedCategory ~= ""

  local lines = {
    string.format("--- Shop: %s ---", shopName),
    string.format("Observed: %d scans", tonumber(shop.scan_count) or 0),
    "",
  }

  if hasCategoryFilter then
    lines[#lines + 1] = string.format("Category filter: %s", normalizedCategory)
    lines[#lines + 1] = ""
  end

  lines[#lines + 1] = "Top Movers:"

  local movers = analysis.topMovers(shopName, 5, normalizedCategory)
  if #movers == 0 then
    lines[#lines + 1] = "None"
    return table.concat(lines, "\n")
  end

  for index, item in ipairs(movers) do
    local turnoverPercent = math.floor((analysis.turnover(item) * 100) + 0.5)
    lines[#lines + 1] = string.format("%d. %s @%d", index, item.description or "unknown", tonumber(item.price) or 0)
    lines[#lines + 1] = string.format("   Sold: %d", tonumber(item.total_sold) or 0)
    lines[#lines + 1] = string.format("   Restocked: %d", tonumber(item.total_restocked) or 0)
    lines[#lines + 1] = string.format("   Turnover: %d%%", turnoverPercent)
  end

  return table.concat(lines, "\n")
end

function runtime.currentShopName()
  local roomInfo = gmcp and gmcp.Room and gmcp.Room.Info
  local rawName = roomInfo and roomInfo.name
  if type(rawName) ~= "string" or normalization.trim(rawName) == "" then
    return nil
  end

  local normalized = normalization.trim(rawName)
  normalized = normalized:gsub("%s*%b()$", "")
  normalized = normalization.trim(normalized)

  if normalized == "" then
    return nil
  end

  return normalized
end

function runtime.resetSnapshot()
  snapshot.reset()
  if snapshot.finalize_timer and killTimer then
    pcall(killTimer, snapshot.finalize_timer)
  end
  snapshot.finalize_timer = nil
end

function runtime.scheduleFinalize()
  if not tempTimer then
    return
  end

  if snapshot.finalize_timer and killTimer then
    pcall(killTimer, snapshot.finalize_timer)
  end

  snapshot.finalize_timer = tempTimer(0.2, function()
    runtime.finalizeSnapshot()
  end)
end

function runtime.beginScan()
  snapshot.active = true
  snapshot.items = {}
  snapshot.last_item_key = nil
  runtime.scheduleFinalize()
end

function runtime.captureItemLine(line)
  if not snapshot.active then
    return
  end

  local parsed = snapshot.parseItemLine(line)
  if not parsed then
    return
  end

  snapshot.addParsedItem(parsed)
  runtime.scheduleFinalize()
end

function runtime.captureWrappedLine(line)
  if not snapshot.active then
    return
  end

  snapshot.appendContinuation(line)
  runtime.scheduleFinalize()
end

function runtime.captureSectionLine()
  if snapshot.active then
    runtime.scheduleFinalize()
  end
end

function runtime.echoScanSummary(shopName, summary)
  if not echo then
    return
  end

  if type(summary) ~= "table" then
    return
  end

  local added = type(summary.added) == "table" and summary.added or {}
  local changed = type(summary.changed) == "table" and summary.changed or {}
  local removed = type(summary.removed) == "table" and summary.removed or {}

  if #added == 0 and #changed == 0 and #removed == 0 then
    return
  end

  local lines = {
    string.format("[shop-monitor] Snapshot updates for %s:", shopName),
  }

  if #added > 0 then
    lines[#lines + 1] = string.format("  Added: %d", #added)
    for _, item in ipairs(added) do
      lines[#lines + 1] = string.format("    + %s @%d (stock %d)", item.description or "unknown", tonumber(item.price) or 0, tonumber(item.stock) or 0)
    end
  end

  if #changed > 0 then
    lines[#lines + 1] = string.format("  Changed: %d", #changed)
    for _, item in ipairs(changed) do
      local fromStock = tonumber(item.stock_prev) or 0
      local toStock = tonumber(item.stock_now) or 0
      local soldDelta = tonumber(item.sold_delta) or 0
      local restockDelta = tonumber(item.restock_delta) or 0
      lines[#lines + 1] = string.format("    ~ %s @%d (%d -> %d, sold +%d, restocked +%d)", item.description or "unknown", tonumber(item.price) or 0, fromStock, toStock, soldDelta, restockDelta)
    end
  end

  if #removed > 0 then
    lines[#lines + 1] = string.format("  Missing from scan (set to stock 0): %d", #removed)
    for _, item in ipairs(removed) do
      lines[#lines + 1] = string.format("    - %s @%d (%d -> 0, sold +%d)", item.description or "unknown", tonumber(item.price) or 0, tonumber(item.stock_prev) or 0, tonumber(item.sold_delta) or 0)
    end
  end

  echo("\n" .. table.concat(lines, "\n") .. "\n")
end

function runtime.reconcileItem(shopName, oldDescription, oldPrice, newDescription, newPrice)
  local normalizedShopName = normalization.trim(shopName)
  local normalizedOldDescription = normalization.trim(oldDescription)
  local normalizedNewDescription = normalization.trim(newDescription)
  local parsedOldPrice = tonumber(oldPrice)
  local parsedNewPrice = tonumber(newPrice)

  if normalizedShopName == "" then
    return false, "Shop name is required."
  end

  if normalizedOldDescription == "" or parsedOldPrice == nil then
    return false, "Old item must include description and numeric price."
  end

  if normalizedNewDescription == "" or parsedNewPrice == nil then
    return false, "New item must include description and numeric price."
  end

  local shop = monitor.state[normalizedShopName]
  if type(shop) ~= "table" or type(shop.items) ~= "table" then
    return false, "No data for that shop."
  end

  local oldKey = normalization.itemKey(normalizedOldDescription, parsedOldPrice)
  local newKey = normalization.itemKey(normalizedNewDescription, parsedNewPrice)

  if oldKey == newKey then
    return false, "Old and new item keys are identical."
  end

  local oldItem = shop.items[oldKey]
  local newItem = shop.items[newKey]

  if type(oldItem) ~= "table" then
    return false, "Old item key not found."
  end

  if type(newItem) ~= "table" then
    return false, "New item key not found."
  end

  newItem.total_sold = (tonumber(newItem.total_sold) or 0) + (tonumber(oldItem.total_sold) or 0)
  newItem.total_restocked = (tonumber(newItem.total_restocked) or 0) + (tonumber(oldItem.total_restocked) or 0)
  newItem.observations = (tonumber(newItem.observations) or 0) + (tonumber(oldItem.observations) or 0)

  local oldFirstSeen = tonumber(oldItem.first_seen)
  local newFirstSeen = tonumber(newItem.first_seen)
  if oldFirstSeen and newFirstSeen then
    newItem.first_seen = math.min(oldFirstSeen, newFirstSeen)
  else
    newItem.first_seen = oldFirstSeen or newFirstSeen
  end

  local oldLastSeen = tonumber(oldItem.last_seen)
  local newLastSeen = tonumber(newItem.last_seen)
  if oldLastSeen and newLastSeen then
    newItem.last_seen = math.max(oldLastSeen, newLastSeen)
  else
    newItem.last_seen = oldLastSeen or newLastSeen
  end

  if not newItem.id and oldItem.id then
    newItem.id = oldItem.id
  end
  if not newItem.id_word and oldItem.id_word then
    newItem.id_word = oldItem.id_word
  end
  if (type(newItem.categories) ~= "table" or next(newItem.categories) == nil) and type(oldItem.categories) == "table" then
    newItem.categories = oldItem.categories
  end
  if (normalization.trim(newItem.category) == "") and normalization.trim(oldItem.category) ~= "" then
    newItem.category = oldItem.category
  end

  shop.items[oldKey] = nil

  persistence.save()
  return true, {
    shop_name = normalizedShopName,
    old_key = oldKey,
    new_key = newKey,
    merged_sold = tonumber(oldItem.total_sold) or 0,
    merged_restocked = tonumber(oldItem.total_restocked) or 0,
    merged_observations = tonumber(oldItem.observations) or 0,
  }
end

function runtime.reconcileCurrentShop(oldDescription, oldPrice, newDescription, newPrice)
  local shopName = runtime.currentShopName()
  if not shopName then
    if echo then
      echo("\n[shop-monitor] GMCP room info missing; cannot determine shop.\n")
    end
    return false
  end

  local ok, result = runtime.reconcileItem(shopName, oldDescription, oldPrice, newDescription, newPrice)
  if not echo then
    return ok, result
  end

  if not ok then
    echo(string.format("\n[shop-monitor] Reconcile failed: %s\n", result or "unknown error"))
    echo("[shop-monitor] Usage: shop reconcile \"<old description>\" <old price> \"<new description>\" <new price>\n")
    return false
  end

  echo(string.format("\n[shop-monitor] Reconciled in %s\n", result.shop_name))
  echo(string.format("[shop-monitor]   old key: %s\n", result.old_key))
  echo(string.format("[shop-monitor]   new key: %s\n", result.new_key))
  echo(string.format("[shop-monitor]   merged sold: %d\n", result.merged_sold or 0))
  echo(string.format("[shop-monitor]   merged restocked: %d\n", result.merged_restocked or 0))
  echo(string.format("[shop-monitor]   merged observations: %d\n", result.merged_observations or 0))
  return true
end

function runtime.finalizeSnapshot()
  snapshot.finalize_timer = nil

  if not snapshot.active then
    return false
  end

  local shopName = runtime.currentShopName()
  if not shopName then
    runtime.resetSnapshot()
    return false
  end

  local guard = delta.snapshotGuard(shopName, snapshot.items, monitor.state)
  if not guard.ok then
    if echo then
      local reason = guard.reason or "unknown"
      echo(string.format("\n[shop-monitor] Snapshot skipped for %s (%s: observed=%d, known=%d, missing=%d).\n", shopName, reason, tonumber(guard.observed) or 0, tonumber(guard.known) or 0, tonumber(guard.missing) or 0))
      echo("[shop-monitor] Tip: use full wares output (not a filtered/partial list) before updating stock history.\n")
    end
    runtime.resetSnapshot()
    return false
  end

  local summary = {}
  local applied = delta.applyShopSnapshot(shopName, snapshot.items, os.time(), monitor.state, summary)
  if applied then
    persistence.save()
    runtime.echoScanSummary(shopName, summary)
  end

  runtime.resetSnapshot()
  return applied
end

function runtime.echoReportForCurrentShop(category)
  local shopName = runtime.currentShopName()
  if not shopName then
    if echo then
      echo("\n[shop-monitor] GMCP room info missing; cannot determine shop.\n")
    end
    return
  end

  local report = analysis.report(shopName, category)
  if echo then
    echo("\n" .. report .. "\n")
  end
end

function runtime.setCategoryForIdWord(idWord, category)
  if not categorization.setCategory(idWord, category, monitor.state) then
    if echo then
      echo("\n[shop-monitor] Usage: shop category set <idword> <category>\n")
    end
    return false
  end

  persistence.save()

  if echo then
    local normalizedWord = normalization.trim(idWord):lower()
    local normalizedCategory = normalization.trim(category):lower()
    echo(string.format("\n[shop-monitor] Category set: %s -> %s\n", normalizedWord, normalizedCategory))
  end

  return true
end

function runtime.echoCategories()
  local categories = categorization.listCategories(monitor.state)
  if not echo then
    return categories
  end

  if #categories == 0 then
    echo("\n[shop-monitor] No categories defined yet.\n")
    return categories
  end

  echo("\n[shop-monitor] Categories:\n")
  for _, category in ipairs(categories) do
    echo(" - " .. category .. "\n")
  end

  return categories
end

function runtime.echoUncategorizedIdWords()
  local idWords = categorization.listUncategorizedIdWords(monitor.state)
  if not echo then
    return idWords
  end

  if #idWords == 0 then
    echo("\n[shop-monitor] All known idWords are categorized.\n")
    return idWords
  end

  echo("\n[shop-monitor] Uncategorized idWords:\n")
  for _, idWord in ipairs(idWords) do
    echo(" - " .. idWord .. "\n")
  end

  return idWords
end

function runtime.removeCategoryForIdWord(idWord, category)
  if not categorization.removeCategory(idWord, category, monitor.state) then
    if echo then
      echo("\n[shop-monitor] Usage: shop category remove <idword> <category>\n")
    end
    return false
  end

  persistence.save()

  if echo then
    local normalizedWord = normalization.trim(idWord):lower()
    local normalizedCategory = normalization.trim(category):lower()
    echo(string.format("\n[shop-monitor] Category removed: %s -/-> %s\n", normalizedWord, normalizedCategory))
  end

  return true
end

function runtime.echoIdWordsInCategory(category)
  local normalizedCategory = normalization.trim(category):lower()
  local idWords = categorization.listIdWordsInCategory(normalizedCategory, monitor.state)
  if not echo then
    return idWords
  end

  if normalizedCategory == "" then
    echo("\n[shop-monitor] Usage: shop category items <category>\n")
    return idWords
  end

  if #idWords == 0 then
    echo(string.format("\n[shop-monitor] No idWords mapped to category '%s'.\n", normalizedCategory))
    return idWords
  end

  echo(string.format("\n[shop-monitor] idWords in category '%s':\n", normalizedCategory))
  for _, idWord in ipairs(idWords) do
    echo(" - " .. idWord .. "\n")
  end

  return idWords
end

function runtime.onProfileLoad()
  persistence.load()
  categorization.ensureMeta(monitor.state)
  runtime.resetSnapshot()
end

if not runtime._initialized then
  runtime.onProfileLoad()
  runtime._initialized = true
end
