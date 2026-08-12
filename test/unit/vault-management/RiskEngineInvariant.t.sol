// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {RiskEngine} from "@vm/RiskEngine.sol";

/// The one invariant that must never break (PRD §6.2 / §10.1):
/// posted margin = maxLoss(book) must cover the book's loss in EVERY feasible world.
/// i.e. for all feasible w:  maxLoss(book) >= -PnL(book, w).
///
/// PnL in a single world is recomputed here independently of the engine's world
/// enumerator, so the test cross-checks the engine rather than restating it.
contract RiskEngineInvariantTest is Test {
    uint constant ONE = 1e6;
    uint constant N = 5; // partition size (McD-style bracket set)

    // Loss of one leg when `winner` is the single YES bracket of the partition.
    function _legPnl(RiskEngine.Leg memory l, uint winner)
        internal
        pure
        returns (int)
    {
        bool yes = l.outcomeId == winner;
        int size = int(l.size);
        int gain = int(ONE - l.price);
        int cost = int(l.price);
        if (l.side == RiskEngine.Side.LONG) {
            return yes ? size * gain : -(size * cost);
        }
        return yes ? -(size * gain) : size * cost;
    }

    function testFuzz_neverUnderMargin(
        uint b0,
        bool s0,
        uint sz0,
        uint p0,
        uint b1,
        bool s1,
        uint sz1,
        uint p1,
        uint winner
    ) public pure {
        // Two legs on a 5-bracket PARTITION; fuzz which bracket, side, size, price, and the winner.
        RiskEngine.Leg[] memory legs = new RiskEngine.Leg[](2);
        legs[0] = RiskEngine.Leg(
            bound(b0, 0, N - 1),
            s0 ? RiskEngine.Side.SHORT : RiskEngine.Side.LONG,
            bound(sz0, 1, 1_000_000),
            bound(p0, 1, ONE - 1)
        );
        legs[1] = RiskEngine.Leg(
            bound(b1, 0, N - 1),
            s1 ? RiskEngine.Side.SHORT : RiskEngine.Side.LONG,
            bound(sz1, 1, 1_000_000),
            bound(p1, 1, ONE - 1)
        );

        RiskEngine.Constraint[] memory cons = new RiskEngine.Constraint[](1);
        uint[] memory set = new uint[](N);
        for (uint i; i < N; i++) {
            set[i] = i;
        }
        cons[0] = RiskEngine.Constraint(RiskEngine.Kind.PARTITION, set);

        int margin = RiskEngine.maxLoss(legs, cons);

        // Every partition winner is a feasible world; margin must cover each one's loss.
        winner = bound(winner, 0, N - 1);
        int lossInWorld = -(_legPnl(legs[0], winner) + _legPnl(legs[1], winner));

        assertGe(margin, lossInWorld, "under-margined for a feasible world");
    }
}
