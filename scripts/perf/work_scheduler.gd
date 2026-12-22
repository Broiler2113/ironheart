class_name WorkScheduler
## Spec v2.3 2.6 rule 3: non-critical work runs in named queues, each within
## its per-frame budget (WorkSchedulerConfig). A job asks `allow(queue)`
## before it runs and `charge(queue, usec)` after; the first job of a queue
## in a frame always runs, so every queue drains, and another runs only if
## one as long as the queue's last job still fits. Queues: "integrity"
## (structural passes), "colliders" (building collider rebuilds), "detach"
## (collapsing sections).

const PATH: String = "res://data/perf/work_scheduler.tres"

## Off: allow() is always true (a test stepping a building by hand).
static var enabled: bool = true
## Microseconds each queue spent in the last finished physics frame (F3).
static var last: Dictionary = {}

## Worst frame (usec) per queue and worst single job, since reset_peaks().
static var peak: Dictionary = {}
static var job_peak: Dictionary = {}

static var _config: WorkSchedulerConfig = null
static var _frame: int = -1
static var _spent: Dictionary = {}  ## queue -> usec this frame
static var _last_job: Dictionary = {}  ## queue -> usec its last job took


static func allow(queue: StringName) -> bool:
	_roll()
	if not enabled or not _spent.has(queue):
		return true
	# Another job only if one like the last still fits.
	return int(_spent[queue]) + int(_last_job.get(queue, 0)) <= int(budget_ms(queue) * 1000.0)


static func charge(queue: StringName, usec: int) -> void:
	_roll()
	_spent[queue] = int(_spent.get(queue, 0)) + usec
	_last_job[queue] = usec
	job_peak[queue] = maxi(int(job_peak.get(queue, 0)), usec)
	peak[queue] = maxi(int(peak.get(queue, 0)), int(_spent[queue]))


static func reset_peaks() -> void:
	peak = {}
	job_peak = {}


static func budget_ms(queue: StringName) -> float:
	if _config == null:
		_config = load(PATH) as WorkSchedulerConfig
	return float(_config.budgets_ms.get(queue, _config.default_ms))


static func _roll() -> void:
	var f: int = Engine.get_physics_frames()
	if f != _frame:
		_frame = f
		last = _spent
		_spent = {}
