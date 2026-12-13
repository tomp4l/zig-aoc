const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Direction = enum {
    up,
    down,
    left,
    right,
};

pub fn GridBuilder(T: type) type {
    return struct {
        cells: std.ArrayList(T) = .empty,
        width: ?usize = null,

        pub const empty: @This() = .{};

        pub fn grid(self: *@This(), allocator: Allocator) !Grid(T) {
            if (self.width) |w| {
                return .{ .cells = try self.cells.toOwnedSlice(allocator), .width = w };
            } else return error.NoWidth;
        }

        pub fn append(self: *@This(), allocator: Allocator, t: T) !void {
            try self.cells.append(allocator, t);
        }

        pub fn nextRow(self: *@This()) !void {
            if (self.width) |w| {
                if (self.cells.items.len % w != 0)
                    return error.UnevenRows;
            } else {
                self.width = self.cells.items.len;
            }
        }

        pub fn deinit(self: *@This(), allocator: Allocator) void {
            self.cells.deinit(allocator);
        }
    };
}

pub fn Grid(T: type) type {
    return struct {
        cells: []T,
        width: usize,

        pub fn deinit(self: *@This(), allocator: Allocator) void {
            allocator.free(self.cells);
        }

        pub fn values(self: *const @This()) []const T {
            return self.cells;
        }

        pub fn getAt(self: *const @This(), index: usize) ?T {
            if (index >= self.cells.len) {
                return null;
            } else {
                return self.cells[index];
            }
        }

        pub fn neighbour(self: *const @This(), index: usize, dir: Direction) ?T {
            if (self.neighbourIndex(index, dir)) |i| {
                return self.getAt(i);
            } else {
                return null;
            }
        }

        pub fn neighbourIndex(self: *const @This(), index: usize, dir: Direction) ?usize {
            return switch (dir) {
                .up => if (index >= self.width) index - self.width else null,
                .down => if (index + self.width < self.count()) index + self.width else null,
                .left => if (index % self.width > 0) index - 1 else null,
                .right => if ((index + 1) % self.width > 0) index + 1 else null,
            };
        }

        pub fn setAt(self: *@This(), index: usize, t: T) !void {
            if (index >= self.cells.len) {
                return error.OutOfBounds;
            } else {
                self.cells[index] = t;
            }
        }

        pub fn count(self: *const @This()) usize {
            return self.cells.len;
        }
    };
}

test "neigbour index" {
    var data: [4]void = undefined;
    const g: Grid(void) = .{
        .cells = &data,
        .width = 2,
    };

    try std.testing.expectEqual(null, g.neighbourIndex(0, .up));
    try std.testing.expectEqual(null, g.neighbourIndex(0, .left));
    try std.testing.expectEqual(1, g.neighbourIndex(0, .right));
    try std.testing.expectEqual(2, g.neighbourIndex(0, .down));

    try std.testing.expectEqual(null, g.neighbourIndex(1, .up));
    try std.testing.expectEqual(0, g.neighbourIndex(1, .left));
    try std.testing.expectEqual(null, g.neighbourIndex(1, .right));
    try std.testing.expectEqual(3, g.neighbourIndex(1, .down));

    try std.testing.expectEqual(0, g.neighbourIndex(2, .up));
    try std.testing.expectEqual(null, g.neighbourIndex(2, .left));
    try std.testing.expectEqual(3, g.neighbourIndex(2, .right));
    try std.testing.expectEqual(null, g.neighbourIndex(2, .down));

    try std.testing.expectEqual(1, g.neighbourIndex(3, .up));
    try std.testing.expectEqual(2, g.neighbourIndex(3, .left));
    try std.testing.expectEqual(null, g.neighbourIndex(3, .right));
    try std.testing.expectEqual(null, g.neighbourIndex(3, .down));
}
