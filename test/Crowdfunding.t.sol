// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {Crowdfunding} from "../src/Crowdfunding.sol";


/// A contributor contract that rejects any incoming ETH.
contract RejectingContributor {
    function contribute(Crowdfunding cf, uint256 campaignId) external payable {
        cf.contribute{value: msg.value}(campaignId);
    }

    function claimRefund(Crowdfunding cf, uint256 campaignId) external {
        cf.claimRefund(campaignId);
    }

    receive() external payable {
        revert("no ETH accepted");
    }
}

contract CrowdfundingReviewFixesTest is Test {
    Crowdfunding internal crowdfunding;
    RejectingContributor internal rejecter;
    address internal creator = makeAddr("creator");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    uint256 internal campaignId;

    function setUp() public {
        crowdfunding = new Crowdfunding();
        rejecter = new RejectingContributor();

        vm.prank(creator);
        campaignId = crowdfunding.createCampaign(100 ether, 3 days);

        // alice, rejecter, bob each contribute 1 ETH (goal of 100 ETH is not met)
        vm.deal(alice, 1 ether);
        vm.prank(alice);
        crowdfunding.contribute{value: 1 ether}(campaignId);

        rejecter.contribute{value: 1 ether}(crowdfunding, campaignId);

        vm.deal(bob, 1 ether);
        vm.prank(bob);
        crowdfunding.contribute{value: 1 ether}(campaignId);

        vm.warp(block.timestamp + 3 days + 1);
    }

    /// One recipient rejects ETH, but the batch still refunds everyone else.
    function test_refundSlice_isolatesFailedRefund() public {
        // expect the contract to record the rejecter's failed refund
        vm.expectEmit(true, true, false, true);
        emit Crowdfunding.RefundFailed(campaignId, address(rejecter), 1 ether);

        crowdfunding.refundSlice(campaignId, 0, 3); // does not revert

        assertEq(alice.balance, 1 ether);
        assertEq(bob.balance, 1 ether);
        assertEq(address(rejecter).balance, 0); // rejecter received nothing
        assertEq(crowdfunding.contributionOf(campaignId, address(rejecter)), 1 ether); // still owed
    }

    /// Creator cannot withdraw after the deadline when the goal is unmet.
    function test_withdraw_revertsWhenGoalUnmet() public {
        vm.prank(creator);
        vm.expectRevert(Crowdfunding.GoalNotMet.selector);
        crowdfunding.withdraw(campaignId);

        assertEq(address(crowdfunding).balance, 3 ether);
    }

    function test_claimRefund() public {
        vm.prank(alice);
        crowdfunding.claimRefund(campaignId);
        assertEq(alice.balance, 1 ether);
        assertEq(crowdfunding.contributionOf(campaignId, alice), 0);

    }
}
