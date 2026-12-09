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

    fn delta(self: Connection) Coord {
        return switch (self) {
            .above => .{ .x = 0, .y = -1 },
            .below => .{ .x = 0, .y = 1 },
            .left => .{ .x = -1, .y = 0 },
            .right => .{ .x = 1, .y = 0 },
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

const Coord = struct {
    x: isize,
    y: isize,
};

const Board = struct {
    map: std.AutoArrayHashMapUnmanaged(Coord, Trace),
    total_pipes: usize,

    fn parse(allocator: Allocator, input: *std.Io.Reader) !Board {
        var map: std.AutoArrayHashMapUnmanaged(Coord, Trace) = .empty;
        errdefer map.deinit(allocator);

        var x: usize = 0;
        var y: usize = 0;

        while (input.takeByte()) |b| {
            if (b == '\n') {
                x = 0;
                y += 1;
            } else if (Trace.parse(b)) |t| {
                try map.put(allocator, .{ .x = @intCast(x), .y = @intCast(y) }, t);
                x += 1;
            } else {
                return error.InvalidTrace;
            }
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        var total_pipes: usize = 0;
        for (map.values()) |t| {
            if (t != .obstruction) total_pipes += 1;
        }

        return .{ .map = map, .total_pipes = total_pipes };
    }

    fn cost(self: *const @This()) usize {
        var total_cost: usize = 0;
        for (self.map.keys(), self.map.values()) |coord, value| {
            const position_cost: usize = @intCast(1 + coord.x * 1000 + coord.y);
            total_cost += value.printCost() * position_cost;
        }
        return total_cost;
    }

    fn component_count(self: *const @This()) usize {
        var total_size: usize = 0;
        for (self.map.values()) |v| {
            if (v != .damaged) total_size += 1;
        }
        return total_size;
    }

    fn coords(self: *const @This()) []const Coord {
        return self.map.keys();
    }

    fn trace(self: *const @This(), coord: Coord) ?Trace {
        return self.map.get(coord);
    }

    fn isValid(self: *const @This(), coord: Coord, t: Trace) bool {
        if (t.connections()) |required_connections| {
            const all_connections: []const Connection = &.{ .above, .below, .left, .right };

            for (all_connections) |connection| {
                const delta = connection.delta();
                const connection_coord: Coord = .{ .x = coord.x + delta.x, .y = coord.y + delta.y };
                // is a required connection
                if (required_connections.first == connection or required_connections.second == connection) {
                    // and another node exists
                    if (self.map.get(connection_coord)) |connected_node| {
                        // cannot connect to obstruction
                        if (connected_node == .obstruction) return false;
                        // and the other node needs connections
                        if (connected_node.connections()) |back_connections| {
                            // and cannot connect to this node
                            if (back_connections.first.connection() != connection and back_connections.second.connection() != connection)
                                return false;
                        }
                    }
                    // cannot connect as no node
                    else return false;
                }
                // or there is a node to connect to
                else if (self.map.get(connection_coord)) |connected_node| {
                    // and that node needs connections
                    if (connected_node.connections()) |back_connections| {
                        // but the connection cannot be made to this node
                        if (back_connections.first.connection() == connection or back_connections.second.connection() == connection)
                            return false;
                    }
                }
            }
            // no reason to not connect in any direction
            return true;
        } else {
            return false;
        }
    }

    fn replace(self: *@This(), coord: Coord, t: Trace) !void {
        if (self.map.getPtr(coord)) |ptr| {
            ptr.* = t;
        } else {
            return error.NotFound;
        }
    }

    fn singularLoop(self: *const @This()) bool {
        var start: ?Coord = null;
        for (self.map.keys(), self.map.values()) |c, t| {
            if (t != .damaged and t != .obstruction) {
                start = c;
                break;
            }
        }
        if (start == null) return false;
        return self.singularLoopOrOpen(start.?);
    }

    fn singularLoopOrOpen(self: *const @This(), start: Coord) bool {
        var prev: ?Coord = null;
        var current = start;

        var count: usize = 0;

        while (prev == null or !std.meta.eql(current, start)) {
            count += 1;
            const t = self.map.get(current) orelse return false;
            if (t.connections()) |c| {
                const first_delta = c.first.delta();
                const maybe_next: Coord = .{
                    .x = current.x + first_delta.x,
                    .y = current.y + first_delta.y,
                };
                if (std.meta.eql(prev, maybe_next)) {
                    const second_delta = c.second.delta();
                    const next: Coord = .{
                        .x = current.x + second_delta.x,
                        .y = current.y + second_delta.y,
                    };
                    prev = current;
                    current = next;
                } else {
                    prev = current;
                    current = maybe_next;
                }
            } else {
                return true;
            }
        }

        return count == self.total_pipes;
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        self.map.deinit(allocator);
    }

    fn debugPrint(self: *const @This()) void {
        var min_x: isize = std.math.maxInt(isize);
        var min_y: isize = std.math.maxInt(isize);
        var max_x: isize = std.math.minInt(isize);
        var max_y: isize = std.math.minInt(isize);

        for (self.map.keys()) |c| {
            if (c.x > max_x) max_x = c.x;
            if (c.y > max_y) max_y = c.y;
            if (c.x < min_x) min_x = c.x;
            if (c.y < min_y) min_y = c.y;
        }

        for (0..@intCast(max_y - min_y + 1)) |dy| {
            for (0..@intCast(max_x - min_x + 1)) |dx| {
                if (self.map.get(.{
                    .x = min_x + @as(isize, @intCast(dx)),
                    .y = min_y + @as(isize, @intCast(dy)),
                })) |t| {
                    std.debug.print("{c}", .{t.toChar()});
                }
            }
            std.debug.print("\n", .{});
        }
    }

    fn clone(self: *const @This(), allocator: Allocator) !@This() {
        return .{
            .map = try self.map.clone(allocator),
        };
    }
};

pub fn run(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    var board: Board = try .parse(allocator, input);
    defer board.deinit(allocator);

    try fillUnambiguous(&board);
    try solution.part1(board.cost());
    try fillAmbiguous(allocator, &board);
    try solution.part2(board.cost());
}

fn fillUnambiguous(board: *Board) !void {
    var size: usize = 0;

    while (size != board.component_count()) {
        size = board.component_count();
        for (board.coords()) |coord| {
            const trace = board.trace(coord) orelse unreachable;
            if (trace == .damaged) {
                var attempt: Trace = .vertical;
                var candidate: ?Trace = null;
                while (true) {
                    if (board.isValid(coord, attempt)) {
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
                    try board.replace(coord, new_trace);
                }
            }
        }
    }
}

const SearchState = struct {
    index: usize,
    step: usize,
    current_attempt: Trace,
    node: std.SinglyLinkedList.Node = .{},
};

fn fillAmbiguous(allocator: Allocator, board: *Board) !void {
    var search_states: std.SinglyLinkedList = .{};
    var steps: std.ArrayList(Coord) = try .initCapacity(allocator, board.coords().len);
    defer steps.deinit(allocator);

    {
        const initial_state = try allocator.create(SearchState);
        initial_state.* = .{
            .index = 0,
            .step = 0,
            .current_attempt = .vertical,
        };

        search_states.prepend(&initial_state.node);
    }
    defer {
        while (search_states.popFirst()) |search_state| {
            const state: *SearchState = @fieldParentPtr("node", search_state);

            allocator.destroy(state);
        }
    }

    while (search_states.popFirst()) |node| {
        const search_state: *SearchState = @fieldParentPtr("node", node);

        while (search_state.step != steps.items.len) {
            if (steps.pop()) |replace| {
                try board.replace(replace, .damaged);
            } else {
                break;
            }
        }

        const coord = board.coords()[search_state.index];
        const trace = board.trace(coord) orelse unreachable;

        if (trace == .damaged) {
            var attempt = search_state.current_attempt;

            var destroy: bool = false;
            defer if (destroy) {
                allocator.destroy(search_state);
            };

            if (attempt.next()) |next_attempt| {
                search_state.current_attempt = next_attempt;
                search_states.prepend(&search_state.node);
            } else {
                destroy = true;
            }

            if (board.isValid(coord, attempt)) {
                try board.replace(coord, attempt);
                if (board.singularLoopOrOpen(coord)) {
                    const new_search_state = try allocator.create(SearchState);

                    new_search_state.* = .{
                        .index = search_state.index,
                        .step = search_state.step + 1,
                        .current_attempt = .vertical,
                    };

                    search_states.prepend(&new_search_state.node);
                    try steps.appendBounded(coord);
                } else {
                    try board.replace(coord, .damaged);
                }
            }
        } else {
            search_state.index += 1;
            search_state.current_attempt = .vertical;

            if (search_state.index >= board.coords().len) {
                allocator.destroy(search_state);

                if (board.singularLoop()) {
                    return;
                }

                continue;
            }

            search_states.prepend(&search_state.node);
        }
    }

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
