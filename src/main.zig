const std = @import("std");

const aoc = @import("aoc");

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;

    const args = init.minimal.args;

    var args_iter = args.iterate();
    // Skip program name
    _ = args_iter.skip();

    // Get year argument
    const year_str = args_iter.next() orelse {
        std.debug.print("Usage: aoc <year> <day>\n", .{});
        std.debug.print("Example: aoc 2019 1\n", .{});
        return error.MissingArguments;
    };
    const year = try std.fmt.parseInt(u16, year_str, 10);

    // Get day argument
    const day_str = args_iter.next() orelse {
        std.debug.print("Usage: aoc <year> <day>\n", .{});
        std.debug.print("Example: aoc 2019 1\n", .{});
        return error.MissingArguments;
    };
    const day = try std.fmt.parseInt(u16, day_str, 10);

    try aoc.runSolution(init.io, allocator, year, day);
}
