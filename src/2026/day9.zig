const std = @import("std");
const Allocator = std.mem.Allocator;

const grid = @import("../grid.zig");
const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const Connections = struct {
    first: Connection,
    second: Connection,
};

const Connection = enum {
    above,
    below,
    left,
    right,

    fn connection(self: Connection) Connection {
        return switch (self) {
            .above => .below,
            .below => .above,
            .left => .right,
            .right => .left,
        };
    }

    fn toGridDirection(self: Connection) grid.Direction {
        return switch (self) {
            .above => .up,
            .below => .down,
            .left => .left,
            .right => .right,
        };
    }
};

const Trace = enum {
    obstruction,
    damaged,
    vertical,
    horizontal,
    below_right,
    below_left,
    above_right,
    above_left,

    fn parse(char: u8) ?Trace {
        return switch (char) {
            '#' => .obstruction,
            '.' => .damaged,
            '|' => .vertical,
            '-' => .horizontal,
            'F' => .below_right,
            '7' => .below_left,
            'L' => .above_right,
            'J' => .above_left,
            else => null,
        };
    }

    fn toChar(self: @This()) u8 {
        return switch (self) {
            .obstruction => '#',
            .damaged => '.',
            .vertical => '|',
            .horizontal => '-',
            .below_right => 'F',
            .below_left => '7',
            .above_right => 'L',
            .above_left => 'J',
        };
    }

    fn next(self: @This()) ?@This() {
        return switch (self) {
            .obstruction => null,
            .damaged => .vertical,
            .vertical => .horizontal,
            .horizontal => .below_right,
            .below_right => .below_left,
            .below_left => .above_right,
            .above_right => .above_left,
            .above_left => null,
        };
    }

    fn connections(self: @This()) ?Connections {
        return switch (self) {
            .obstruction => null,
            .damaged => null,
            .vertical => .{
                .first = .above,
                .second = .below,
            },
            .horizontal => .{
                .first = .left,
                .second = .right,
            },
            .below_right => .{
                .first = .below,
                .second = .right,
            },
            .below_left => .{
                .first = .below,
                .second = .left,
            },
            .above_right => .{
                .first = .above,
                .second = .right,
            },
            .above_left => .{
                .first = .above,
                .second = .left,
            },
        };
    }

    fn printCost(self: @This()) usize {
        return switch (self) {
            .obstruction => 0,
            .damaged => 0,
            .vertical => 2,
            .horizontal => 3,
            .below_right => 5,
            .below_left => 7,
            .above_right => 11,
            .above_left => 13,
        };
    }
};

const Board = struct {
    cell_grid: grid.Grid(Trace),
    total_pipes: usize,

    fn parse(allocator: Allocator, input: *std.Io.Reader) !Board {
        var total_pipes: usize = 0;
        var cell_grid: grid.GridBuilder(Trace) = .empty;
        defer cell_grid.deinit(allocator);

        while (input.takeByte()) |b| {
            if (b == '\n') {
                cell_grid.nextRow() catch return error.InvalidFormat;
            } else if (Trace.parse(b)) |t| {
                try cell_grid.append(allocator, t);

                if (t != .obstruction) total_pipes += 1;
            } else {
                return error.InvalidTrace;
            }
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        return .{
            .total_pipes = total_pipes,
            .cell_grid = try cell_grid.grid(allocator),
        };
    }

    fn cost(self: *const @This()) usize {
        var total_cost: usize = 0;
        for (self.cell_grid.values(), 0..) |value, index| {
            const x = index % self.cell_grid.width;
            const y = index / self.cell_grid.width;
            const position_cost = 1 + x * 1000 + y;
            total_cost += value.printCost() * position_cost;
        }
        return total_cost;
    }

    fn componentCount(self: *const @This()) usize {
        var total_size: usize = 0;
        for (self.cell_grid.values()) |v| {
            if (v != .damaged) total_size += 1;
        }
        return total_size;
    }

    fn trace(self: *const @This(), index: usize) ?Trace {
        return self.cell_grid.getAt(index);
    }

    fn isValid(self: *const @This(), index: usize, t: Trace) bool {
        const required_connections = t.connections() orelse return false;
        const all_connections: []const Connection = &.{ .above, .below, .left, .right };

        for (all_connections) |connection| {
            if (required_connections.first == connection or required_connections.second == connection) {
                const connected_node =
                    self.cell_grid.neighbour(index, connection.toGridDirection()) orelse
                    return false;

                if (connected_node == .obstruction) return false;
                if (connected_node.connections()) |back_connections| {
                    if (back_connections.first.connection() != connection and back_connections.second.connection() != connection)
                        return false;
                }
            } else if (self.cell_grid.neighbour(index, connection.toGridDirection())) |connected_node| {
                if (connected_node.connections()) |back_connections| {
                    if (back_connections.first.connection() == connection or back_connections.second.connection() == connection)
                        return false;
                }
            }
        }
        return true;
    }

    fn replace(self: *@This(), index: usize, t: Trace) !void {
        try self.cell_grid.setAt(index, t);
    }

    fn singularLoopOrOpen(self: *const @This(), start: usize) bool {
        var prev: ?usize = null;
        if (start >= self.cell_grid.count()) return false;
        var current = start;
        var loop_count: usize = 0;

        while (prev == null or current != start) {
            loop_count += 1;
            const t = self.cell_grid.getAt(current) orelse unreachable;
            const c = t.connections() orelse return true;

            const first_next = self.cell_grid.neighbourIndex(current, c.first.toGridDirection()) orelse return false;
            const next = if (prev != null and prev.? == first_next)
                self.cell_grid.neighbourIndex(current, c.second.toGridDirection()) orelse return false
            else
                first_next;

            prev = current;
            current = next;
        }

        return loop_count == self.total_pipes;
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        self.cell_grid.deinit(allocator);
    }

    fn debugPrint(self: *const @This()) void {
        for (self.cells.items, 0..) |t, index| {
            std.debug.print("{c}", .{t.toChar()});
            if ((index + 1) % self.width == 0) {
                std.debug.print("\n", .{});
            }
        }
    }

    fn count(self: *const @This()) usize {
        return self.cell_grid.count();
    }
};

pub fn run(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    var board: Board = try .parse(allocator, input);
    defer board.deinit(allocator);

    try fillUnambiguous(&board);
    try solution.part1(board.cost());
    try fillAmbiguous(&board);
    try solution.part2(board.cost());
}

fn fillUnambiguous(board: *Board) !void {
    var size: usize = 0;

    while (size != board.componentCount()) {
        size = board.componentCount();
        for (0..board.count()) |i| {
            const trace = board.trace(i) orelse unreachable;
            if (trace == .damaged) {
                var attempt: Trace = .vertical;
                var candidate: ?Trace = null;
                while (true) {
                    if (board.isValid(i, attempt)) {
                        if (candidate == null) {
                            candidate = attempt;
                        } else {
                            candidate = null;
                            break;
                        }
                    }
                    attempt = attempt.next() orelse break;
                }
                if (candidate) |new_trace| {
                    try board.replace(i, new_trace);
                }
            }
        }
    }
}

fn backtrack(board: *Board, i: usize) bool {
    var index = i;
    while (true) : (index += 1) {
        if (index >= board.count()) return true;
        if (board.trace(index).? == .damaged) {
            break;
        }
    }

    var attempt: ?Trace = .vertical;
    while (attempt) |t| : (attempt = t.next()) {
        if (board.isValid(index, t)) {
            board.replace(index, t) catch unreachable;
            if (board.singularLoopOrOpen(index) and
                backtrack(board, index + 1))
            {
                return true;
            }
            board.replace(index, .damaged) catch unreachable;
        }
    }
    return false;
}

fn fillAmbiguous(board: *Board) !void {
    if (!backtrack(board, 0))
        return error.NoSolution;
}

test "example" {
    const example_input: []const u8 =
        \\...#..
        \\......
        \\F...F.
        \\L..7..
        \\......
        \\...#..
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "290521",
        "662985",
    );
}

test "bigger example" {
    const example_input =
        \\..........
        \\.|.F..|...
        \\..|....-..
        \\...L.F-..J
        \\L...#...-.
        \\.....-...|
        \\..7#L..|..
        \\|.........
        \\..||..-.-.
        \\..........
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "1853455",
        "2663193",
    );
}
