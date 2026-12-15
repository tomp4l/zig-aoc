const std = @import("std");
const Allocator = std.mem.Allocator;

const grid = @import("../grid.zig");
const root = @import("../root.zig");
const Solution = root.Solution;
const testing = @import("../testing.zig");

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

    fn opposite(self: Direction) Direction {
        return switch (self) {
            .up => .down,
            .down => .up,
            .right => .left,
            .left => .right,
        };
    }
};

const Room = struct {
    id: u8,
    recursive: grid.Grid(u8),
    mundane: grid.Grid(Mundane),

    fn parse(allocator: Allocator, input: *std.Io.Reader) !Room {
        var recursive: grid.GridBuilder(u8) = .empty;
        var mundane: grid.GridBuilder(Mundane) = .empty;
        defer recursive.deinit(allocator);
        defer mundane.deinit(allocator);

        var room = try input.takeDelimiter('\n') orelse return error.InvalidFormat;
        const room_prefix = "Room \"";
        const room_suffix = "\":";
        if (!std.mem.startsWith(u8, room, room_prefix)) return error.InvalidFormat;
        if (!std.mem.endsWith(u8, room, room_suffix)) return error.InvalidFormat;
        const id_str = room[room_prefix.len .. room.len - room_suffix.len];
        if (id_str.len != 1) return error.InvalidFormat;
        const id = id_str[0];

        if (!std.mem.eql(u8, "", try input.takeDelimiter('\n') orelse return error.InvalidInput)) return error.InvalidFormat;

        var has_prev = false;

        while (input.takeByte()) |c| {
            if (c == '\n') {
                if (!has_prev) {
                    break;
                } else {
                    try recursive.nextRow();
                    has_prev = false;
                    continue;
                }
            }
            try recursive.append(allocator, c);
            has_prev = true;
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        while (input.takeByte()) |c| {
            switch (c) {
                '#' => try mundane.append(allocator, .wall),
                '.' => try mundane.append(allocator, .floor),
                '\n' => {
                    if (!has_prev) {
                        break;
                    } else {
                        try mundane.nextRow();
                        has_prev = false;
                        continue;
                    }
                },
                else => return error.InvalidFormat,
            }
            has_prev = true;
        } else |err| {
            if (err != error.EndOfStream) {
                return err;
            }
        }

        return .{
            .id = id,
            .recursive = try recursive.grid(allocator),
            .mundane = try mundane.grid(allocator),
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
        errdefer {
            for (rooms.items) |*r| r.deinit(allocator);
            rooms.deinit(allocator);
        }
        var size: ?usize = null;
        while (input.peekByte()) |b| {
            if (b == '\n')
                try input.discardAll(1)
            else if (b != 'R')
                return error.InvalidFormat;
            try rooms.append(allocator, try .parse(allocator, input));
            const new_room = rooms.last().?;

            if (size) |s| {
                if (s != new_room.recursive.count()) return error.UnevenSize;
                if (new_room.mundane.count() != new_room.recursive.count()) return error.UnevenSize;
            } else {
                size = new_room.mundane.count();
                if (new_room.mundane.count() != new_room.recursive.count()) return error.UnevenSize;
            }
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

    fn bfsFrom(
        allocator: Allocator,
        room: *const Room,
        start: usize,
        targets: []const struct { index: usize, out: *?usize },
    ) !void {
        const State = struct {
            distance: usize,
            position_index: usize,
        };
        var states: std.ArrayList(State) = .empty;
        defer states.deinit(allocator);

        var visited: std.DynamicBitSetUnmanaged = try .initEmpty(allocator, room.mundane.count());
        defer visited.deinit(allocator);

        try states.append(allocator, .{
            .distance = 0,
            .position_index = start,
        });
        var head: usize = 0;
        while (head < states.items.len) : (head += 1) {
            const s = states.items[head];
            if (visited.isSet(s.position_index)) continue;
            visited.set(s.position_index);

            if (room.mundane.getAt(s.position_index)) |m| {
                if (m == .wall) continue;
            } else {
                continue;
            }

            for (targets) |target| {
                if (s.position_index == target.index) {
                    target.out.* = s.distance;
                }
            }
            const new_distance = s.distance + 1;

            for (0..4) |d_i| {
                const dir: grid.Direction = @fromBackingInt(@intCast(d_i));
                if (room.mundane.neighbourIndex(s.position_index, dir)) |n| {
                    try states.append(allocator, .{ .position_index = n, .distance = new_distance });
                }
            }
        }
    }

    fn calculate(room: *const Room, allocator: Allocator) !@This() {
        var i: usize = 0;
        while (room.mundane.get(0, i) != .floor) : (i += 1) {}

        const end_index = i * 2;

        const left_opening: usize = room.mundane.index(0, i) orelse return error.InvalidRoom;
        const right_opening: usize = room.mundane.index(end_index, i) orelse return error.InvalidRoom;
        const up_opening: usize = room.mundane.index(i, 0) orelse return error.InvalidRoom;
        const down_opening: usize = room.mundane.index(i, end_index) orelse return error.InvalidRoom;

        var distances: @This() = .{};

        try bfsFrom(allocator, room, left_opening, &.{
            .{ .index = up_opening, .out = &distances.left_up },
            .{ .index = down_opening, .out = &distances.left_down },
            .{ .index = right_opening, .out = &distances.left_right },
        });

        try bfsFrom(allocator, room, up_opening, &.{
            .{ .index = right_opening, .out = &distances.up_right },
            .{ .index = down_opening, .out = &distances.up_down },
        });

        try bfsFrom(allocator, room, right_opening, &.{
            .{ .index = down_opening, .out = &distances.right_down },
        });

        return distances;
    }
};

const RoomDistances = struct {
    costs: ['z' - '0' + 1]?RoomDistance,

    fn fromRooms(rooms: *const Rooms, allocator: Allocator) !@This() {
        var self: @This() = .{ .costs = @splat(null) };

        for (rooms.rooms) |room| {
            self.set(room.id, try .calculate(&room, allocator));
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
    if (rooms.rooms.len == 0) return error.NoRooms;
    const first_room = rooms.rooms[0];
    const width: usize = first_room.mundane.width;

    const State = struct {
        index: usize,
        cost: usize,
        entry: Direction,

        fn compare(_: void, a: @This(), b: @This()) std.math.Order {
            return std.math.order(a.cost, b.cost);
        }
    };

    const start_dirs = [_]Direction{ .left, .up, .right };
    var queue: std.PriorityQueue(State, void, State.compare) = .initContext({});
    defer queue.deinit(allocator);

    var visited: std.DynamicBitSetUnmanaged = try .initEmpty(allocator, first_room.mundane.count() * 4);
    defer visited.deinit(allocator);

    for (0..9) |_| {
        var next_costs: RoomDistances = .{ .costs = @splat(null) };

        for (rooms.rooms) |r| {
            var room_dist: RoomDistance = .{};
            for (start_dirs) |start_dir| {
                visited.unsetAll();

                // only works because of special input, every recursive level can only enter/exit from middle
                const idx = width / 2;
                const maybe_index: ?usize = switch (start_dir) {
                    .left => r.recursive.index(0, idx),
                    .up => r.recursive.index(idx, 0),
                    .right => r.recursive.index(width - 1, idx),
                    .down => unreachable,
                };
                if (maybe_index == null) return error.InvalidRecursive;
                const index = maybe_index.?;
                try queue.push(allocator, .{
                    .index = index,
                    .cost = 0,
                    .entry = start_dir,
                });

                // dijkstra
                while (queue.pop()) |state| {
                    const visited_index = state.index * 4 + @backingInt(state.entry);
                    if (visited.isSet(visited_index)) continue;
                    visited.set(visited_index);

                    const id = r.recursive.getAt(state.index) orelse unreachable;
                    const cost = costs.get(id);

                    const coord = r.recursive.coord(state.index).?;

                    if (coord.x == width - 1) {
                        if (cost.get(state.entry, .right)) |cc| {
                            switch (start_dir) {
                                .left => updateMin(&room_dist.left_right, state.cost + cc),
                                .up => updateMin(&room_dist.up_right, state.cost + cc),
                                .right, .down => {},
                            }
                        }
                    }
                    if (coord.y == 0) {
                        if (cost.get(state.entry, .up)) |cc| {
                            if (start_dir == .left) {
                                updateMin(&room_dist.left_up, state.cost + cc);
                            }
                        }
                    }
                    if (coord.y == width - 1) {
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

                        const next_index = switch (exit_dir) {
                            .up => r.recursive.neighbourIndex(state.index, .up),
                            .down => r.recursive.neighbourIndex(state.index, .down),
                            .left => r.recursive.neighbourIndex(state.index, .left),
                            .right => r.recursive.neighbourIndex(state.index, .right),
                        };

                        if (next_index) |n| {
                            const entry: Direction = exit_dir.opposite();
                            if (cost.get(state.entry, exit_dir)) |room_cost| {
                                try queue.push(allocator, .{
                                    .index = n,
                                    .entry = entry,
                                    .cost = state.cost + room_cost + 1,
                                });
                            }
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
