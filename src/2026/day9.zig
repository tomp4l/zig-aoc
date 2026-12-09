const std = @import("std");
const Allocator = std.mem.Allocator;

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
    cells: std.ArrayList(Trace),
    width: usize,
    total_pipes: usize,

    fn parse(allocator: Allocator, input: *std.Io.Reader) !Board {
        var cells: std.ArrayList(Trace) = .empty;
        errdefer cells.deinit(allocator);

        var width: ?usize = null;
        var current_width: usize = 0;
        var total_pipes: usize = 0;

        while (input.takeByte()) |b| {
            if (b == '\n') {
                if (current_width == 0) continue;
                if (width) |w| {
                    if (w != current_width) return error.InvalidFormat;
                } else {
                    width = current_width;
                }
                current_width = 0;
            } else if (Trace.parse(b)) |t| {
                try cells.append(allocator, t);
                if (t != .obstruction) total_pipes += 1;
                current_width += 1;
            } else {
                return error.InvalidTrace;
            }
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        if (current_width > 0) {
            if (width) |w| {
                if (w != current_width) return error.InvalidFormat;
            } else {
                width = current_width;
            }
        }

        return .{
            .cells = cells,
            .width = width orelse return error.InvalidFormat,
            .total_pipes = total_pipes,
        };
    }

    fn neighbor(self: *const @This(), index: usize, dir: Connection) ?usize {
        return switch (dir) {
            .above => if (index >= self.width) index - self.width else null,
            .below => if (index + self.width < self.cells.items.len) index + self.width else null,
            .left => if (index % self.width > 0) index - 1 else null,
            .right => if ((index + 1) % self.width > 0) index + 1 else null,
        };
    }

    fn cost(self: *const @This()) usize {
        var total_cost: usize = 0;
        for (self.cells.items, 0..) |value, index| {
            const x = index % self.width;
            const y = index / self.width;
            const position_cost = 1 + x * 1000 + y;
            total_cost += value.printCost() * position_cost;
        }
        return total_cost;
    }

    fn componentCount(self: *const @This()) usize {
        var total_size: usize = 0;
        for (self.cells.items) |v| {
            if (v != .damaged) total_size += 1;
        }
        return total_size;
    }

    fn trace(self: *const @This(), index: usize) ?Trace {
        if (index >= self.cells.items.len) return null;
        return self.cells.items[index];
    }

    fn isValid(self: *const @This(), index: usize, t: Trace) bool {
        const required_connections = t.connections() orelse return false;
        const all_connections: []const Connection = &.{ .above, .below, .left, .right };

        for (all_connections) |connection| {
            if (required_connections.first == connection or required_connections.second == connection) {
                const neighbor_index = self.neighbor(index, connection) orelse return false;
                const connected_node = self.cells.items[neighbor_index];
                if (connected_node == .obstruction) return false;
                if (connected_node.connections()) |back_connections| {
                    if (back_connections.first.connection() != connection and back_connections.second.connection() != connection)
                        return false;
                }
            } else if (self.neighbor(index, connection)) |neighbor_index| {
                const connected_node = self.cells.items[neighbor_index];
                if (connected_node.connections()) |back_connections| {
                    if (back_connections.first.connection() == connection or back_connections.second.connection() == connection)
                        return false;
                }
            }
        }
        return true;
    }

    fn replace(self: *@This(), index: usize, t: Trace) !void {
        if (index < self.cells.items.len) {
            self.cells.items[index] = t;
        } else {
            return error.NotFound;
        }
    }

    fn singularLoopOrOpen(self: *const @This(), start: usize) bool {
        var prev: ?usize = null;
        var current = start;
        var loop_count: usize = 0;

        while (prev == null or current != start) {
            loop_count += 1;
            const t = self.cells.items[current];
            const c = t.connections() orelse return true;

            const first_next = self.neighbor(current, c.first) orelse return false;
            const next = if (prev != null and prev.? == first_next)
                self.neighbor(current, c.second) orelse return false
            else
                first_next;

            prev = current;
            current = next;
        }

        return loop_count == self.total_pipes;
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        self.cells.deinit(allocator);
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
        return self.cells.items.len;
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
