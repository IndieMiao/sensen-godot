extends UiModalPanel
## The dynamic farm's buy and sell panels (SEN-C-684; design SEN-C-682 D-1848 §1, owner SEN-Q-1079 — LOCK-15 / LOCK-16
## reconsidered, dynamic farm only): Jasmine's counter (parcel_counter.gd) and Scott's Animals and Kitchen Upgrades
## (animals_sheet.gd, kitchen_upgrades.gd), once bottom drawers, are one kind of UI v3 modal panel (C-85 ⑥: hero object +
## name tag + ✕):
##   width 336 (the screen's 360 less 12 each side: the shelf row's name, price, stepper and Buy do not fit in 288)
##   inset top 28 (the hero's room) / sides 12 / foot 16, blocks 8 apart
##   top kept: once open, a change of height (a picked stack's card, a card folding away, rows coming and going) moves
##   only the foot, so the cell or row under the finger stays (UiModalPanel.keep_top)
## The town hosts it in its ModalStack's drawer layer under a clear scrim (the panel's own shows, M-04 / M-05), so Back,
## the stack's close and the toast's place work as they did for the drawers. ✕ and a scrim tap emit `close_requested`.
## Toasts: over the panel's fixed decision area (action_area(): the counter's picked card), else 8 under its foot.

const WIDTH := 336.0
const SIDE := 12.0
const FOOT := 16.0
const GAP := 8
## Under the panel's foot, the toast's top (SEN-C-682 §1: 8 under it, off the keys and cells).
const TOAST_GAP := 8.0

## M-04 starts this long after open() (`motion/delay/handoff`, 80, when the greeting card hands over: it leaves by M-05).
var enter_delay := 0.0

func _init(title_ := "", hero_: Texture2D = null) -> void:
	super(title_, hero_)
	width = WIDTH
	keep_top = true
	set_insets(SIDE, FOOT)
	body.add_theme_constant_override(&"separation", GAP)

## The panel's fixed decision area, which a toast sits above; null: the toast goes under the foot.
func action_area() -> Control: return null

## The panel's foot on screen (global y), where it settles (not where M-04's scale draws it meanwhile).
func foot() -> float: return (get_global_transform() * Vector2(0.0, frame.position.y + frame.size.y)).y

## What fades in after the hero and the tag on opening (M-06): the grid's cells, the cards.
func entering() -> Array: return []

## Once in the tree: M-04 after `enter_delay` (at once with reduced motion), then M-06 — the hero, the tag and entering()
## fading in one after another.
func present() -> void:
	if enter_delay > 0.0 and not UiMotion.reduced and is_inside_tree():
		frame.modulate.a = 0.0
		scrim.modulate.a = 0.0
		await get_tree().create_timer(UiKit.secs(enter_delay), true).timeout
		if closing or not is_inside_tree(): return
		scrim.modulate.a = 1.0
	open()
	stagger(entering())

## ModalStack's animate_out: M-05 with the panel's own scrim; `done` frees the layer (the stack's clear scrim with it).
func play_out(_stack_scrim: CanvasItem, done: Callable) -> void:
	closing = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiMotion.panel_out(frame, scrim, done)
