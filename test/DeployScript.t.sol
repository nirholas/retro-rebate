// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.26;

import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";

import {RetroRebateHook} from "src/hooks/RetroRebateHook.sol";
import {DeployRetroRebate} from "script/Deploy.s.sol";
import {ForgeTest} from "./utils/ForgeTest.sol";

/// @notice The deploy script takes the skim and the epoch length from the environment, because both are constructor
/// arguments that cannot change after deployment. A script that deployed with unset parameters would revert
/// `InvalidEpoch` on the first real deployment, so these tests pin how the input is read and that what it reads is
/// accepted by the hook's constructor.
/// @dev Process environment variables are shared by every test Foundry runs in parallel, so exactly one test touches
/// the environment and the rest exercise the pure functions the script builds on.
contract DeployScriptTest is ForgeTest {
    uint160 internal constant FLAGS =
        uint160(Hooks.AFTER_INITIALIZE_FLAG | Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG);

    DeployRetroRebate internal script;

    function setUp() public {
        setUpForge();
        script = new DeployRetroRebate();
    }

    function test_readsTheSkimAndEpochFromTheEnvironment() public {
        vm.setEnv("SKIM_BPS", "5000");
        vm.setEnv("EPOCH_LENGTH", "86400");
        assertEq(script.skimFromEnv(), 5_000);
        assertEq(script.epochLengthFromEnv(), 86_400);
    }

    function test_theValuesTheScriptReadsAreAcceptedByTheHookConstructor() public {
        RetroRebateHook hook = RetroRebateHook(
            deployHookTo(
                "src/hooks/RetroRebateHook.sol:RetroRebateHook",
                FLAGS,
                abi.encode(address(manager), script.checkedSkim(5_000), script.checkedEpochLength(1 days))
            )
        );
        assertEq(hook.skimBps(), 5_000);
        assertEq(hook.epochLength(), 1 days);
    }

    function test_revertsWhenTheSkimOverflowsItsField() public {
        uint256 tooBig = uint256(type(uint24).max) + 1;
        vm.expectRevert(abi.encodeWithSelector(DeployRetroRebate.SkimValueTooLarge.selector, tooBig));
        script.checkedSkim(tooBig);
    }

    function test_revertsWhenTheEpochOverflowsItsField() public {
        uint256 tooBig = uint256(type(uint32).max) + 1;
        vm.expectRevert(abi.encodeWithSelector(DeployRetroRebate.EpochValueTooLarge.selector, tooBig));
        script.checkedEpochLength(tooBig);
    }
}
