-- TNS|Brick Drone|TNE
-- Brick Drone: a Breakout-style brick breaker for the RadioMaster TX16S
-- (EdgeTX 2.10 color screen, 480x272). Right stick left/right (aileron)
-- or touch-drag moves the paddle. ENTER = start / launch / next level /
-- restart. EXIT = quit. Never uses PAGE.

local W, H = 480, 272
local TOP = 24                 -- top of play field (HUD above)
local PAD_Y, PAD_H = 252, 10
local PAD_W, PAD_WIDE = 72, 112
local R = 5                    -- ball radius
local COLS, ROWS = 12, 6
local BW, BH, GAP = 36, 14, 2
local BX0, BY0 = 12, 34
local NB = COLS * ROWS
local MAXBALLS, MAXPU = 3, 3
local HS_FILE = "/SCRIPTS/TOOLS/BrickDrone.dat"

local floor, abs, sqrt, sin, cos = math.floor, math.abs, math.sqrt, math.sin, math.cos
local min, max, random = math.min, math.max, math.random
local PI = math.pi

local RGB = lcd.RGB
local C_BG, C_HUD, C_HUDLINE, C_WHITE, C_GREY, C_YELLOW, C_CYAN, C_GREEN, C_ORANGE
local C_PADDLE, C_PADDLE2, C_BALL, C_BALL2, C_HARD, C_HARD2, C_PANEL, C_PANELB, C_DARK
local ROWCOL, ROWCOL2, PUCOL

-- state
local state                    -- "title", "ready", "play", "clear", "over"
local stateT, lastT
local score, hi, newHi, lives, level
local bricks, brickLeft
local balls, pus
local padX, padW, wideT, slowT
local speed
local touchActive, touchDX
local nowT = 0

-- persistence -------------------------------------------------------------
local function loadHi()
  hi = 0
  pcall(function()
    local f = io.open(HS_FILE, "r")
    if f then
      local n = tonumber(io.read(f, 32) or "")
      io.close(f)
      if n and n > 0 then hi = floor(n) end
    end
  end)
end

local function saveHi()
  if score > hi then hi = score; newHi = true end
  pcall(function()
    local f = io.open(HS_FILE, "w")
    if f then io.write(f, tostring(hi) .. "\n"); io.close(f) end
  end)
end

-- levels --------------------------------------------------------------------
-- '.' empty, '1' brick, '2' hard brick (2 hits)
local LAYOUTS = {
  { "111111111111", "111111111111", "111111111111", "111111111111", "111111111111", "............" },
  { "..11111111..", ".1111111111.", "111111111111", "111111111111", ".1111111111.", "..11111111.." },
  { "1.1.1.1.1.1.", ".1.1.1.1.1.1", "1.1.1.1.1.1.", ".1.1.1.1.1.1", "1.1.1.1.1.1.", ".1.1.1.1.1.1" },
  { "222222222222", "211111111112", "212222222212", "212222222212", "211111111112", "222222222222" },
  { ".....22.....", "....2112....", "...211112...", "..21111112..", ".2111111112.", "211111111112" },
}

local function brickX(c) return BX0 + c * (BW + GAP) end
local function brickY(r) return BY0 + r * (BH + GAP) end

local function setupLevel()
  local lay = LAYOUTS[(level - 1) % #LAYOUTS + 1]
  local tough = level > #LAYOUTS
  brickLeft = 0
  for r = 0, ROWS - 1 do
    local line = lay[r + 1]
    for c = 0, COLS - 1 do
      local b = bricks[r * COLS + c + 1]
      local ch = string.sub(line, c + 1, c + 1)
      if ch == "2" or (ch == "1" and tough and r < 2) then
        b.hp = 2
      elseif ch == "1" then
        b.hp = 1
      else
        b.hp = 0
      end
      if b.hp > 0 then brickLeft = brickLeft + 1 end
    end
  end
  speed = min(175 + (level - 1) * 18, 300)
end

local function placeBallOnPaddle(b)
  b.hitT = nowT
  b.active = true
  b.stuck = true
  b.x = padX
  b.y = PAD_Y - R - 1
  b.vx, b.vy = 0, 0
end

local function clearPower()
  for i = 1, MAXPU do pus[i].active = false end
  wideT, slowT = 0, 0
  padW = PAD_W
end

local function resetBalls()
  for i = 1, MAXBALLS do balls[i].active = false end
  placeBallOnPaddle(balls[1])
  clearPower()
  state = "ready"
end

local function newGame()
  score, lives, level = 0, 3, 1
  newHi = false
  padX = W / 2
  setupLevel()
  resetBalls()
end

local function launch()
  for i = 1, MAXBALLS do
    local b = balls[i]
    if b.active and b.stuck then
      b.stuck = false
      b.hitT = nowT
      local a = (random() - 0.5) * 0.8      -- small random angle from straight up
      b.vx = speed * sin(a)
      b.vy = -speed * cos(a)
    end
  end
  state = "play"
end

-- power-ups -----------------------------------------------------------------
local function dropPower(x, y)
  if random(1, 100) > 14 then return end
  for i = 1, MAXPU do
    local p = pus[i]
    if not p.active then
      p.active = true
      p.x, p.y = x, y
      p.kind = random(1, 3)     -- 1 wide, 2 multi, 3 slow
      return
    end
  end
end

local function countBalls()
  local n = 0
  for i = 1, MAXBALLS do if balls[i].active then n = n + 1 end end
  return n
end

local function applyPower(kind)
  score = score + 25
  if kind == 1 then
    wideT = 1500
    padW = PAD_WIDE
  elseif kind == 2 then
    -- split: add balls from existing ones
    for i = 1, MAXBALLS do
      local src = balls[i]
      if src.active and not src.stuck and countBalls() < MAXBALLS then
        for j = 1, MAXBALLS do
          local nb = balls[j]
          if not nb.active then
            nb.active, nb.stuck = true, false
            nb.hitT = nowT
            nb.x, nb.y = src.x, src.y
            local sp = sqrt(src.vx * src.vx + src.vy * src.vy)
            local a = math.atan2(src.vx, -src.vy)
            local na = a + ((countBalls() % 2 == 0) and 0.5 or -0.5)
            nb.vx = sp * sin(na)
            nb.vy = -sp * cos(na)
            if nb.vy > -40 and nb.vy < 40 then nb.vy = -sp * 0.6 end
            break
          end
        end
      end
    end
  else
    slowT = 800
  end
end

-- physics -------------------------------------------------------------------
local function hitBrick(b)
  -- returns true if the ball hit a brick
  local c = floor((b.x - BX0) / (BW + GAP))
  local r = floor((b.y - BY0) / (BH + GAP))
  for rr = r - 1, r + 1 do
    for cc = c - 1, c + 1 do
      if rr >= 0 and rr < ROWS and cc >= 0 and cc < COLS then
        local br = bricks[rr * COLS + cc + 1]
        if br.hp > 0 then
          local x0, y0 = brickX(cc), brickY(rr)
          local x1, y1 = x0 + BW, y0 + BH
          if b.x + R > x0 and b.x - R < x1 and b.y + R > y0 and b.y - R < y1 then
            -- overlap on each axis decides the bounce side
            local ox = min(b.x + R - x0, x1 - (b.x - R))
            local oy = min(b.y + R - y0, y1 - (b.y - R))
            if ox < oy then
              b.vx = -b.vx
              b.x = b.x + ((b.x < x0 + BW / 2) and -(ox + 0.5) or (ox + 0.5))
            else
              b.vy = -b.vy
              b.y = b.y + ((b.y < y0 + BH / 2) and -(oy + 0.5) or (oy + 0.5))
            end
            br.hp = br.hp - 1
            if br.hp == 0 then
              brickLeft = brickLeft - 1
              score = score + 10 * level
              dropPower(x0 + BW / 2, y0 + BH / 2)
            else
              score = score + 5
            end
            b.hitT = nowT
            return true
          end
        end
      end
    end
  end
  return false
end

local function bouncePaddle(b)
  local half = padW / 2
  if b.vy > 0 and b.y + R >= PAD_Y and b.y - R <= PAD_Y + PAD_H and b.x >= padX - half - R and b.x <= padX + half + R then
    local rel = (b.x - padX) / half
    if rel < -1 then rel = -1 elseif rel > 1 then rel = 1 end
    local sp = sqrt(b.vx * b.vx + b.vy * b.vy)
    sp = min(sp * 1.015, speed * 1.45)       -- rally gets a little faster
    local a = rel * (PI / 3)                 -- up to 60 degrees
    b.vx = sp * sin(a)
    b.vy = -sp * cos(a)
    b.y = PAD_Y - R - 0.5
    b.hitT = nowT
    return true
  end
  return false
end

local function moveBall(b, dt, slow)
  local dist = sqrt(b.vx * b.vx + b.vy * b.vy) * dt * slow
  local steps = floor(dist / 3) + 1
  local sdt = dt * slow / steps
  for s = 1, steps do
    b.x = b.x + b.vx * sdt
    b.y = b.y + b.vy * sdt
    if b.x < R then b.x = R; b.vx = abs(b.vx) end
    if b.x > W - R then b.x = W - R; b.vx = -abs(b.vx) end
    if b.y < TOP + R then b.y = TOP + R; b.vy = abs(b.vy) end
    if b.y > H + 20 then b.active = false; return end
    bouncePaddle(b)
    hitBrick(b)
    -- never let the ball go (almost) flat, or it can bounce sideways forever
    local sp = sqrt(b.vx * b.vx + b.vy * b.vy)
    local minvy = sp * 0.3
    if abs(b.vy) < minvy then
      b.vy = (b.vy < 0) and -minvy or minvy
      local vx = sqrt(sp * sp - minvy * minvy)
      b.vx = (b.vx < 0) and -vx or vx
    end
    -- safety: if nothing has been hit for a long time, count it as a lost ball
    if nowT - b.hitT > 2500 then b.active = false; return end
  end
end

-- drawing -------------------------------------------------------------------
local function drawDrone(cx, cy, w, col)
  -- paddle drawn as a little quadcopter seen from the front
  local h = PAD_H
  local x = floor(cx - w / 2)
  lcd.drawFilledRectangle(x + 8, cy, w - 16, h, col)
  lcd.drawFilledRectangle(x + 8, cy, w - 16, 3, C_PADDLE2)
  -- arms and motors
  lcd.drawFilledRectangle(x, cy + 3, 10, 4, col)
  lcd.drawFilledRectangle(x + w - 10, cy + 3, 10, 4, col)
  lcd.drawLine(x + 2, cy - 3, x + 14, cy - 3, SOLID, C_GREY)
  lcd.drawLine(x + w - 15, cy - 3, x + w - 3, cy - 3, SOLID, C_GREY)
  lcd.drawFilledCircle(x + 5, cy + 4, 2, C_DARK)
  lcd.drawFilledCircle(x + w - 6, cy + 4, 2, C_DARK)
  -- camera
  lcd.drawFilledRectangle(floor(cx) - 3, cy + 3, 6, 5, C_DARK)
end

local function drawHud()
  lcd.drawFilledRectangle(0, 0, W, TOP - 2, C_HUD)
  lcd.drawLine(0, TOP - 2, W - 1, TOP - 2, SOLID, C_HUDLINE)
  lcd.drawText(6, 1, "SCORE " .. score, SMLSIZE + C_WHITE)
  lcd.drawText(W / 2, 1, "LEVEL " .. level, SMLSIZE + C_CYAN + CENTER)
  lcd.drawText(376, 1, "BEST " .. max(hi, score), SMLSIZE + C_YELLOW + RIGHT)
  lcd.drawText(386, 1, "LIVES", SMLSIZE + C_GREY)
  for i = 1, 3 do
    local col = (i <= lives) and C_GREEN or C_DARK
    lcd.drawFilledCircle(430 + (i - 1) * 14, 12, 5, col)
  end
end

local function drawBricks()
  for r = 0, ROWS - 1 do
    for c = 0, COLS - 1 do
      local b = bricks[r * COLS + c + 1]
      if b.hp > 0 then
        local x, y = brickX(c), brickY(r)
        if b.hp == 2 then
          lcd.drawFilledRectangle(x, y, BW, BH, C_HARD)
          lcd.drawRectangle(x + 2, y + 2, BW - 4, BH - 4, C_HARD2)
        else
          lcd.drawFilledRectangle(x, y, BW, BH, ROWCOL[r + 1])
          lcd.drawFilledRectangle(x, y, BW, 3, ROWCOL2[r + 1])
        end
      end
    end
  end
end

local PUTEXT = { "W", "M", "S" }
local function drawPowerups()
  for i = 1, MAXPU do
    local p = pus[i]
    if p.active then
      local x, y = floor(p.x), floor(p.y)
      lcd.drawFilledRectangle(x - 9, y - 7, 18, 14, PUCOL[p.kind])
      lcd.drawRectangle(x - 9, y - 7, 18, 14, C_WHITE)
      lcd.drawText(x, y - 7, PUTEXT[p.kind], SMLSIZE + C_WHITE + CENTER)
    end
  end
end

local function drawBalls()
  for i = 1, MAXBALLS do
    local b = balls[i]
    if b.active then
      local x, y = floor(b.x), floor(b.y)
      if y + R < H then
      lcd.drawFilledCircle(x, y, R, C_BALL)
      lcd.drawFilledCircle(x - 1, y - 1, 2, C_BALL2)
      end
    end
  end
end

local function panel(title, l1, l2, col)
  lcd.drawFilledRectangle(70, 118, 340, 104, C_PANEL)
  lcd.drawRectangle(70, 118, 340, 104, C_PANELB, 2)
  lcd.drawText(W / 2, 124, title, DBLSIZE + col + CENTER)
  lcd.drawText(W / 2, 168, l1, C_WHITE + CENTER)
  lcd.drawText(W / 2, 192, l2, SMLSIZE + C_GREY + CENTER)
end

local function drawTitle()
  lcd.clear(C_BG)
  -- decorative bricks
  for c = 0, COLS - 1 do
    local x = brickX(c)
    lcd.drawFilledRectangle(x, 24, BW, 10, ROWCOL[(c % ROWS) + 1])
  end
  lcd.drawText(W / 2 + 3, 54, "BRICK DRONE", DBLSIZE + C_DARK + CENTER)
  lcd.drawText(W / 2, 51, "BRICK DRONE", DBLSIZE + C_ORANGE + CENTER)
  lcd.drawText(W / 2, 128, "BEST  " .. hi, MIDSIZE + C_YELLOW + CENTER)
  drawDrone(W / 2, 176, PAD_W, C_PADDLE)
  lcd.drawFilledCircle(W / 2, 168, R, C_BALL)
  lcd.drawText(W / 2, 200, "Move the right stick left/right or drag to move", SMLSIZE + C_WHITE + CENTER)
  lcd.drawText(W / 2, 218, "Catch falling W = wide   M = multi-ball   S = slow", SMLSIZE + C_CYAN + CENTER)
  if floor(getTime() / 50) % 2 == 0 then
    lcd.drawText(W / 2, 242, "Press ENTER to start", C_GREEN + CENTER)
  end
end

local function drawField()
  lcd.clear(C_BG)
  drawHud()
  drawBricks()
  drawPowerups()
  drawDrone(padX, PAD_Y, padW, (wideT > 0) and C_GREEN or C_PADDLE)
  drawBalls()
  if slowT > 0 then lcd.drawText(6, TOP + 2, "SLOW", TINSIZE + C_CYAN) end
end

-- main ----------------------------------------------------------------------
local function init()
  C_BG = RGB(10, 14, 34)
  C_HUD = RGB(20, 26, 56)
  C_HUDLINE = RGB(70, 90, 160)
  C_WHITE = RGB(240, 240, 245)
  C_GREY = RGB(150, 155, 175)
  C_DARK = RGB(60, 64, 84)
  C_YELLOW = RGB(255, 215, 60)
  C_CYAN = RGB(80, 220, 255)
  C_GREEN = RGB(70, 220, 110)
  C_ORANGE = RGB(255, 140, 30)
  C_PADDLE = RGB(255, 90, 40)
  C_PADDLE2 = RGB(255, 170, 110)
  C_BALL = RGB(255, 240, 120)
  C_BALL2 = RGB(255, 255, 230)
  C_HARD = RGB(170, 175, 190)
  C_HARD2 = RGB(90, 95, 115)
  C_PANEL = RGB(16, 20, 48)
  C_PANELB = RGB(255, 140, 30)
  ROWCOL = { RGB(235, 60, 60), RGB(245, 140, 40), RGB(240, 215, 50), RGB(70, 200, 90), RGB(60, 150, 240), RGB(170, 90, 230) }
  ROWCOL2 = { RGB(255, 140, 140), RGB(255, 200, 130), RGB(255, 245, 160), RGB(160, 240, 170), RGB(150, 205, 255), RGB(215, 175, 250) }
  PUCOL = { RGB(40, 170, 80), RGB(200, 60, 190), RGB(40, 130, 220) }

  bricks = {}
  for i = 1, NB do bricks[i] = { hp = 0 } end
  balls = {}
  for i = 1, MAXBALLS do balls[i] = { active = false, stuck = false, x = 0, y = 0, vx = 0, vy = 0, hitT = 0 } end
  pus = {}
  for i = 1, MAXPU do pus[i] = { active = false, x = 0, y = 0, kind = 1 } end
  padX, padW = W / 2, PAD_W
  wideT, slowT = 0, 0
  score, lives, level = 0, 3, 1
  newHi = false
  touchActive = false
  math.randomseed(getTime())
  loadHi()
  setupLevel()
  for i = 1, MAXBALLS do balls[i].active = false end
  placeBallOnPaddle(balls[1])
  state = "title"
  stateT = getTime()
  lastT = getTime()
end

local function handleTouch(event, ts)
  if type(ts) ~= "table" or ts.x == nil then return end
  if event == EVT_TOUCH_FIRST then
    touchActive = true
    touchDX = padX - ts.x
    if abs(touchDX) > padW then touchDX = 0 end    -- tap far away: jump there
  elseif event == EVT_TOUCH_SLIDE and touchActive then
    padX = ts.x + touchDX
  elseif event == EVT_TOUCH_BREAK then
    touchActive = false
  end
end

local function movePaddle(dt)
  if not touchActive then
    local a = getValue("ail") or 0
    if a > 1024 then a = 1024 elseif a < -1024 then a = -1024 end
    if abs(a) < 40 then a = 0 end
    padX = padX + (a / 1024) * 520 * dt
  end
  local half = padW / 2
  if padX < half then padX = half elseif padX > W - half then padX = W - half end
end

local function update(dt)
  if wideT > 0 then wideT = wideT - dt * 100; if wideT <= 0 then padW = PAD_W end end
  if slowT > 0 then slowT = slowT - dt * 100 end

  -- power-ups fall
  for i = 1, MAXPU do
    local p = pus[i]
    if p.active then
      p.y = p.y + 85 * dt
      if p.y > H + 10 then
        p.active = false
      elseif p.y + 7 >= PAD_Y and p.y - 7 <= PAD_Y + PAD_H and abs(p.x - padX) <= padW / 2 + 9 then
        p.active = false
        applyPower(p.kind)
      end
    end
  end

  if state == "ready" then
    local b = balls[1]
    b.x = padX
    b.y = PAD_Y - R - 1
    return
  end

  local slow = (slowT > 0) and 0.65 or 1
  for i = 1, MAXBALLS do
    local b = balls[i]
    if b.active and not b.stuck then moveBall(b, dt, slow) end
  end

  if brickLeft <= 0 then
    state = "clear"
    stateT = getTime()
    score = score + 100
    if score > hi then hi = score; newHi = true end
    return
  end

  if countBalls() == 0 then
    lives = lives - 1
    if lives <= 0 then
      state = "over"
      stateT = getTime()
      saveHi()
    else
      resetBalls()
    end
  end
end

local function run(event, touchState)
  if event == EVT_VIRTUAL_EXIT then
    if state ~= "title" then saveHi() end
    return 1
  end

  local now = getTime()
  nowT = now
  local dt = (now - lastT) / 100        -- seconds
  lastT = now
  if dt > 0.1 then dt = 0.1 elseif dt < 0 then dt = 0 end

  handleTouch(event, touchState)
  local enter = (event == EVT_VIRTUAL_ENTER) or (event == EVT_TOUCH_TAP and (state ~= "play" and state ~= "ready"))
  local tapLaunch = (event == EVT_TOUCH_TAP and state == "ready")

  if state == "title" then
    movePaddle(dt)
    if enter and now - stateT > 30 then newGame() end
    drawTitle()
    return 0
  end

  if state == "ready" or state == "play" then
    movePaddle(dt)
    if (event == EVT_VIRTUAL_ENTER or tapLaunch) and state == "ready" then launch() end
    update(dt)
    drawField()
    if state == "ready" then
      lcd.drawText(W / 2, 170, "Press ENTER to launch", C_WHITE + CENTER)
    end
    return 0
  end

  if state == "clear" then
    drawField()
    panel("LEVEL " .. level .. " CLEAR!", "Score " .. score, "Press ENTER for the next level", C_GREEN)
    if enter and now - stateT > 50 then
      level = level + 1
      setupLevel()
      padW = PAD_W
      resetBalls()
    end
    return 0
  end

  -- game over
  drawField()
  if newHi then
    panel("GAME OVER", "NEW HIGH SCORE!  " .. score, "Press ENTER to play again", C_YELLOW)
  else
    panel("GAME OVER", "Score " .. score .. "    Best " .. hi, "Press ENTER to play again", C_ORANGE)
  end
  if enter and now - stateT > 50 then
    newGame()
    stateT = now
    for i = 1, MAXBALLS do balls[i].active = false end
    padX = W / 2
    placeBallOnPaddle(balls[1])
  end
  return 0
end

return { init = init, run = run }
