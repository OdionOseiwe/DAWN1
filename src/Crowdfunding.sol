// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
contract Crowdfunding is ReentrancyGuard {
    struct Campaign {
        address creator;
        uint256 goal;
        uint256 deadline;
        uint256 totalRaised;
        bool withdrawn;
        address[] contributors;
        mapping(address => uint256) contributions;
    }

    error InvalidCampaign();
    error InvalidGoal();
    error InvalidDuration();
    error CampaignEnded();
    error ZeroContribution();
    error NotCreator();
    error CannotWithdrawYet();
    error AlreadyWithdrawn();
    error RefundsNotAvailable();
    error TransferFailed();
    error NothingToRefund();
    error InvalidRange();

    event CampaignCreated(
        uint256 indexed campaignId,
        address indexed creator,
        uint256 goal,
        uint256 deadline
    );
    event Contributed(
        uint256 indexed campaignId,
        address indexed contributor,
        uint256 amount
    );
    event Withdrawn(
        uint256 indexed campaignId,
        address indexed creator,
        uint256 amount
    );
    event Refunded(
        uint256 indexed campaignId,
        address indexed contributor,
        uint256 amount
    );

    uint256 public nextCampaignId;
    mapping(uint256 => Campaign) private campaigns;

    modifier validCampaign(uint256 campaignId) {
        if (campaignId >= nextCampaignId) {
            revert InvalidCampaign();
        }
        _;
    }

    function createCampaign(
        uint256 _goal,
        uint256 _durationSeconds
    ) external returns (uint256 campaignId) {
        if (_goal == 0) {
            revert InvalidGoal();
        }
        if (_durationSeconds == 0) {
            revert InvalidDuration();
        }

        campaignId = nextCampaignId++;
        Campaign storage c = campaigns[campaignId];
        c.creator = msg.sender;
        c.goal = _goal;
        c.deadline = block.timestamp + _durationSeconds;

        emit CampaignCreated(campaignId, msg.sender, _goal, c.deadline);
    }

    function contribute(
        uint256 campaignId
    ) external payable validCampaign(campaignId) {
        Campaign storage c = campaigns[campaignId];
        if (block.timestamp >= c.deadline) {
            revert CampaignEnded();
        }
        if (msg.value == 0) {
            revert ZeroContribution();
        }

        if (c.contributions[msg.sender] == 0) {
            c.contributors.push(msg.sender);
        }

        c.contributions[msg.sender] += msg.value;
        c.totalRaised += msg.value;

        emit Contributed(campaignId, msg.sender, msg.value);
    }


    function claimRefund(uint256 campaignId) external nonReentrant validCampaign(campaignId) {
        Campaign storage c = campaigns[campaignId];
        if(block.timestamp < c.deadline || c.totalRaised >= c.goal || c.withdrawn) {
            revert RefundsNotAvailable();
        }
        uint256 amount = c.contributions[msg.sender];
        if(amount == 0) {
            revert NothingToRefund();
        }
        c.contributions[msg.sender] = 0;
        emit Refunded(campaignId, msg.sender, amount);
        (bool ok,) = payable(msg.sender).call{value:amount}("");
        if(!ok) {
            revert TransferFailed();
        }
    }

    function refundSlice(uint256 campaignId, uint256 start, uint256 end) external nonReentrant validCampaign(campaignId){
        Campaign storage c = campaigns[campaignId];
        if(block.timestamp < c.deadline || c.totalRaised >= c.goal || c.withdrawn) {
            revert RefundsNotAvailable();
        }
        if(start >= end || end > c.contributors.length){
            revert InvalidRange();

        }
        for(uint256 i = start; i < end ; i++){
            address account = c.contributors[i];
            uint256 amount = c.contributions[account];
            if(amount == 0) {
                continue;
            }
            c.contributions[account] = 0;
            emit Refunded(campaignId, account, amount);
            (bool ok,) = payable(account).call{value:amount}("");
            if(!ok) {
                revert TransferFailed();
            }
        }
    }
    function withdraw(
        uint256 campaignId
    ) external validCampaign(campaignId) {
        Campaign storage c = campaigns[campaignId];
        if (msg.sender != c.creator) {
            revert NotCreator();
        }
        if (c.withdrawn) {
            revert AlreadyWithdrawn();
        }

        bool deadlineReached = block.timestamp >= c.deadline;
        bool goalMet = c.totalRaised >= c.goal;

        if (!deadlineReached && !goalMet) {
            revert CannotWithdrawYet();
        }

        uint256 amount = c.totalRaised;
        c.withdrawn = true;

        emit Withdrawn(campaignId, msg.sender, amount);

        (bool ok, ) = payable(msg.sender).call{value: amount}("");
        if (!ok) {
            revert TransferFailed();
        }
    }


    function getCampaign(
        uint256 campaignId
    )
    external
    view
    validCampaign(campaignId)
    returns (
        address creator,
        uint256 goal,
        uint256 deadline,
        uint256 totalRaised,
        bool withdrawn,
        uint256 contributorCount
    )
    {
        Campaign storage c = campaigns[campaignId];
        return (
            c.creator,
            c.goal,
            c.deadline,
            c.totalRaised,
            c.withdrawn,
            c.contributors.length
        );
    }

    function contributionOf(
        uint256 campaignId,
        address contributor
    ) external view validCampaign(campaignId) returns (uint256) {
        return campaigns[campaignId].contributions[contributor];
    }
}