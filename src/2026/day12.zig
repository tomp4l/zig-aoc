const std = @import("std");
const Allocator = std.mem.Allocator;

const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

const Coord = struct {
    x: isize,
    y: isize,
};

const Mundane = enum {
    wall,
    floor,
};

const Direction = enum {
    up,
    down,
    left,
    right,

    fn idx(self: @This()) usize {
        return @backingInt(self);
    }
};

const Room = struct {
    id: u8,
    recursive: std.AutoArrayHashMapUnmanaged(Coord, u8),
    mundane: std.AutoArrayHashMapUnmanaged(Coord, Mundane),

    fn parse(allocator: Allocator, input: *std.Io.Reader) !Room {
        var recursive: std.AutoArrayHashMapUnmanaged(Coord, u8) = .empty;
        var mundane: std.AutoArrayHashMapUnmanaged(Coord, Mundane) = .empty;
        errdefer recursive.deinit(allocator);
        errdefer mundane.deinit(allocator);

        var room = try input.takeDelimiter('\n') orelse return error.InvalidFormat;
        const room_prefix = "Room \"";
        const room_suffix = "\":";
        if (!std.mem.startsWith(u8, room, room_prefix)) return error.InvalidFormat;
        if (!std.mem.endsWith(u8, room, room_suffix)) return error.InvalidFormat;
        const id_str = room[room_prefix.len .. room.len - room_suffix.len];
        if (id_str.len != 1) return error.InvalidFormat;
        const id = id_str[0];

        if (!std.mem.eql(u8, "", try input.takeDelimiter('\n') orelse return error.InvalidInput)) return error.InvalidFormat;

        var x: isize = 0;
        var y: isize = 0;
        while (input.takeByte()) |c| {
            if (c == '\n') {
                if (x == 0) {
                    break;
                } else {
                    x = 0;
                    y += 1;
                    continue;
                }
            }
            try recursive.put(allocator, .{ .x = x, .y = y }, c);
            x += 1;
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        x = 0;
        y = 0;
        while (input.takeByte()) |c| {
            switch (c) {
                '#' => try mundane.put(allocator, .{ .x = x, .y = y }, .wall),
                '.' => try mundane.put(allocator, .{ .x = x, .y = y }, .floor),
                '\n' => {
                    if (x == 0) {
                        break;
                    } else {
                        x = 0;
                        y += 1;
                        continue;
                    }
                },
                else => return error.InvalidFormat,
            }
            x += 1;
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        return .{
            .id = id,
            .recursive = recursive,
            .mundane = mundane,
        };
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        self.mundane.deinit(allocator);
        self.recursive.deinit(allocator);
    }
};

const Rooms = struct {
    rooms: []Room,

    fn parse(allocator: Allocator, input: *std.Io.Reader) !Rooms {
        var rooms: std.ArrayList(Room) = .empty;
        while (input.peekByte()) |b| {
            if (b == '\n')
                try input.discardAll(1)
            else if (b != 'R')
                return error.InvalidFormat;
            try rooms.append(allocator, try .parse(allocator, input));
        } else |err| {
            if (err != error.EndOfStream) {
                return error.ReadFailed;
            }
        }
        return .{
            .rooms = try rooms.toOwnedSlice(allocator),
        };
    }

    fn deinit(self: *@This(), allocator: Allocator) void {
        for (self.rooms) |*room|
            room.deinit(allocator);
        allocator.free(self.rooms);
    }
};

const RoomDistance = struct {
    left_up: ?usize = null,
    left_right: ?usize = null,
    left_down: ?usize = null,
    up_right: ?usize = null,
    up_down: ?usize = null,
    right_down: ?usize = null,

    fn get(self: @This(), a: Direction, b: Direction) ?usize {
        if (a == b) return null;
        return switch (a) {
            .left => switch (b) {
                .up => self.left_up,
                .right => self.left_right,
                .down => self.left_down,
                .left => unreachable,
            },
            .up => switch (b) {
                .left => self.left_up,
                .right => self.up_right,
                .down => self.up_down,
                .up => unreachable,
            },
            .right => switch (b) {
                .left => self.left_right,
                .up => self.up_right,
                .down => self.right_down,
                .right => unreachable,
            },
            .down => switch (b) {
                .left => self.left_down,
                .up => self.up_down,
                .right => self.right_down,
                .down => unreachable,
            },
        };
    }

    fn calcuate(room: *const Room, allocator: Allocator) !@This() {
        var i: isize = 0;
        while (room.mundane.get(.{ .x = 0, .y = i }) != .floor) : (i += 1) {}

        const end_index = i * 2;

        const left_opening: Coord = .{ .x = 0, .y = i };
        const right_opening: Coord = .{ .x = end_index, .y = i };
        const up_opening: Coord = .{ .x = i, .y = 0 };
        const down_opening: Coord = .{ .x = i, .y = end_index };

        if (room.mundane.get(left_opening) != .floor) return error.InvalidRoom;
        if (room.mundane.get(right_opening) != .floor) return error.InvalidRoom;
        if (room.mundane.get(up_opening) != .floor) return error.InvalidRoom;
        if (room.mundane.get(down_opening) != .floor) return error.InvalidRoom;

        var visited: std.AutoHashMapUnmanaged(Coord, void) = .empty;
        defer visited.deinit(allocator);

        const State = struct {
            distance: usize,
            coord: Coord,
        };

        var states: std.ArrayList(State) = .empty;
        defer states.deinit(allocator);

        try states.append(allocator, .{
            .distance = 0,
            .coord = left_opening,
        });

        var distances: @This() = .{};
        var head: usize = 0;
        while (head < states.items.len) : (head += 1) {
            const s = states.items[head];
            if ((try visited.getOrPut(allocator, s.coord)).found_existing)
                continue;
            if (room.mundane.get(s.coord)) |m| {
                if (m == .wall) continue;
            } else {
                continue;
            }
            if (std.meta.eql(s.coord, up_opening)) {
                distances.left_up = s.distance;
                continue;
            }
            if (std.meta.eql(s.coord, right_opening)) {
                distances.left_right = s.distance;
                continue;
            }
            if (std.meta.eql(s.coord, down_opening)) {
                distances.left_down = s.distance;
                continue;
            }
            const new_distance = s.distance + 1;
            try states.appendSlice(allocator, &.{
                .{ .coord = .{ .x = s.coord.x + 1, .y = s.coord.y }, .distance = new_distance },
                .{ .coord = .{ .x = s.coord.x - 1, .y = s.coord.y }, .distance = new_distance },
                .{ .coord = .{ .x = s.coord.x, .y = s.coord.y + 1 }, .distance = new_distance },
                .{ .coord = .{ .x = s.coord.x, .y = s.coord.y - 1 }, .distance = new_distance },
            });
        }

        states.clearRetainingCapacity();
        head = 0;
        try states.append(allocator, .{
            .distance = 0,
            .coord = up_opening,
        });
        visited.clearRetainingCapacity();

        while (head < states.items.len) : (head += 1) {
            const s = states.items[head];
            if ((try visited.getOrPut(allocator, s.coord)).found_existing)
                continue;
            if (room.mundane.get(s.coord)) |m| {
                if (m == .wall) continue;
            } else {
                continue;
            }
            if (std.meta.eql(s.coord, down_opening)) {
                distances.up_down = s.distance;
                continue;
            }
            if (std.meta.eql(s.coord, right_opening)) {
                distances.up_right = s.distance;
                continue;
            }
            const new_distance = s.distance + 1;
            try states.appendSlice(allocator, &.{
                .{ .coord = .{ .x = s.coord.x + 1, .y = s.coord.y }, .distance = new_distance },
                .{ .coord = .{ .x = s.coord.x - 1, .y = s.coord.y }, .distance = new_distance },
                .{ .coord = .{ .x = s.coord.x, .y = s.coord.y + 1 }, .distance = new_distance },
                .{ .coord = .{ .x = s.coord.x, .y = s.coord.y - 1 }, .distance = new_distance },
            });
        }

        states.clearRetainingCapacity();
        head = 0;
        try states.append(allocator, .{
            .distance = 0,
            .coord = right_opening,
        });
        visited.clearRetainingCapacity();

        while (head < states.items.len) : (head += 1) {
            const s = states.items[head];
            if ((try visited.getOrPut(allocator, s.coord)).found_existing)
                continue;
            if (room.mundane.get(s.coord)) |m| {
                if (m == .wall) continue;
            } else {
                continue;
            }
            if (std.meta.eql(s.coord, down_opening)) {
                distances.right_down = s.distance;
                break;
            }
            const new_distance = s.distance + 1;
            try states.appendSlice(allocator, &.{
                .{ .coord = .{ .x = s.coord.x + 1, .y = s.coord.y }, .distance = new_distance },
                .{ .coord = .{ .x = s.coord.x - 1, .y = s.coord.y }, .distance = new_distance },
                .{ .coord = .{ .x = s.coord.x, .y = s.coord.y + 1 }, .distance = new_distance },
                .{ .coord = .{ .x = s.coord.x, .y = s.coord.y - 1 }, .distance = new_distance },
            });
        }

        return distances;
    }
};

const RoomDistances = struct {
    costs: ['z' - '0' + 1]?RoomDistance,

    fn fromRooms(rooms: *const Rooms, allocator: Allocator) !@This() {
        var self: @This() = .{ .costs = @splat(null) };

        for (rooms.rooms) |room| {
            self.set(room.id, try .calcuate(&room, allocator));
        }

        return self;
    }

    fn get(self: *const @This(), id: u8) RoomDistance {
        return self.costs[id - '0'] orelse unreachable;
    }

    fn set(self: *@This(), id: u8, costs: RoomDistance) void {
        self.costs[id - '0'] = costs;
    }
};

fn updateMin(slot: *?usize, val: usize) void {
    if (slot.*) |curr| {
        slot.* = @min(val, curr);
    } else {
        slot.* = val;
    }
}

pub fn run(allocator: Allocator, input: *std.Io.Reader, solution: *Solution) !void {
    var rooms = try Rooms.parse(allocator, input);
    defer rooms.deinit(allocator);

    var costs: RoomDistances = try .fromRooms(&rooms, allocator);
    var width: usize = 0;

    for (rooms.rooms[0].mundane.keys()) |k| {
        width = @max(width, @as(usize, @intCast(k.x + 1)));
    }

    const State = struct {
        coord: Coord,
        cost: usize,
        entry: Direction,

        fn compare(_: void, a: @This(), b: @This()) std.math.Order {
            return std.math.order(a.cost, b.cost);
        }
    };

    const start_dirs = [_]Direction{ .left, .up, .right };

    for (0..9) |_| {
        var next_costs: RoomDistances = .{ .costs = @splat(null) };

        for (rooms.rooms) |r| {
            var room_dist: RoomDistance = .{};

            for (start_dirs) |start_dir| {
                var queue: std.PriorityQueue(State, void, State.compare) = .initContext({});
                defer queue.deinit(allocator);

                for (0..width) |idx| {
                    const coord: Coord = switch (start_dir) {
                        .left => .{ .x = 0, .y = @intCast(idx) },
                        .up => .{ .x = @intCast(idx), .y = 0 },
                        .right => .{ .x = @intCast(width - 1), .y = @intCast(idx) },
                        .down => unreachable,
                    };
                    try queue.push(allocator, .{
                        .coord = coord,
                        .cost = 0,
                        .entry = start_dir,
                    });
                }

                var visited: std.AutoHashMapUnmanaged(Coord, [4]bool) = .empty;
                defer visited.deinit(allocator);

                while (queue.pop()) |state| {
                    const visited_state = try visited.getOrPutValue(allocator, state.coord, @splat(false));
                    if (visited_state.value_ptr[state.entry.idx()]) continue;
                    visited_state.value_ptr[state.entry.idx()] = true;

                    const id = r.recursive.get(state.coord) orelse unreachable;
                    const cost = costs.get(id);

                    if (state.coord.x == width - 1) {
                        if (cost.get(state.entry, .right)) |cc| {
                            switch (start_dir) {
                                .left => updateMin(&room_dist.left_right, state.cost + cc),
                                .up => updateMin(&room_dist.up_right, state.cost + cc),
                                .right, .down => {},
                            }
                        }
                    }
                    if (state.coord.y == 0) {
                        if (cost.get(state.entry, .up)) |cc| {
                            if (start_dir == .left) {
                                updateMin(&room_dist.left_up, state.cost + cc);
                            }
                        }
                    }
                    if (state.coord.y == width - 1) {
                        if (cost.get(state.entry, .down)) |cc| {
                            switch (start_dir) {
                                .left => updateMin(&room_dist.left_down, state.cost + cc),
                                .up => updateMin(&room_dist.up_down, state.cost + cc),
                                .right => updateMin(&room_dist.right_down, state.cost + cc),
                                .down => {},
                            }
                        }
                    }

                    for (0..4) |i| {
                        const exit_dir: Direction = @fromBackingInt(@intCast(i));
                        if (exit_dir == state.entry) continue;
                        var c = state.coord;
                        switch (exit_dir) {
                            .up => c.y -= 1,
                            .down => c.y += 1,
                            .left => c.x -= 1,
                            .right => c.x += 1,
                        }
                        if (!r.recursive.contains(c)) continue;

                        const entry: Direction = switch (exit_dir) {
                            .up => .down,
                            .down => .up,
                            .left => .right,
                            .right => .left,
                        };
                        if (cost.get(state.entry, exit_dir)) |room_cost| {
                            try queue.push(allocator, .{
                                .coord = c,
                                .entry = entry,
                                .cost = state.cost + room_cost + 1,
                            });
                        }
                    }
                }
            }

            next_costs.set(r.id, room_dist);
        }

        costs = next_costs;
    }
    try solution.part1(costs.get('T').left_right orelse return error.NoPath);
    try solution.part2("merry xmas");
}

test "example" {
    const example_input: []const u8 =
        \\Room "T":
        \\
        \\92tt9
        \\2929t
        \\TTt2T
        \\ttt29
        \\99t9t
        \\
        \\##.##
        \\##..#
        \\..#..
        \\#...#
        \\##.##
        \\
        \\
        \\Room "t":
        \\
        \\t9tt9
        \\9t2tt
        \\t9t9t
        \\tt22t
        \\9tt29
        \\
        \\##.##
        \\##..#
        \\..#..
        \\#..##
        \\##.##
        \\
        \\
        \\Room "9":
        \\
        \\92229
        \\ttt9t
        \\t2ttt
        \\t9t29
        \\9tt9t
        \\
        \\##.##
        \\###.#
        \\..#..
        \\#.###
        \\##.##
        \\
        \\
        \\Room "2":
        \\
        \\92299
        \\222t2
        \\222t2
        \\9t222
        \\29229
        \\
        \\##.##
        \\#..##
        \\..#..
        \\##..#
        \\##.##
    ;

    try testing.assertSolutionOutput(
        run,
        example_input,
        "19472200",
        null,
    );
}
