class_name WorkSchedulerConfig
extends Resource
## WorkScheduler's per-frame budgets (data/perf/work_scheduler.tres). Their
## sum is the spec v2.3 2.2 destruction/simulation budget.

@export var budgets_ms: Dictionary = {}  ## queue name -> ms a physics frame
@export var default_ms: float = 0.0  ## a queue not listed
