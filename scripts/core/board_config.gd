class_name BoardConfig
extends Resource

enum FoldScope {
	PERSONAL,
	SHARED,
}

@export_range(5, 8, 1) var grid_size: int = 5
@export_range(30, 300, 15) var round_seconds: int = 90
@export_range(3, 5, 1) var min_word_length: int = 3
@export var fold_enabled: bool = true
@export var fold_permanent: bool = false
@export var fold_scope: FoldScope = FoldScope.PERSONAL
@export_range(1, 3, 1) var fold_size: int = 1
