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
    error GoalNotMet();
    error InvalidRecipient();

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
    /// @notice Emitted when a batch refund to one contributor fails.
    /// Their balance is restored so they can still claim it later.
    event RefundFailed(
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
        if (block.timestamp >= c.deadline || c.withdrawn) {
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
        _claimRefund(campaignId, payable(msg.sender));
    }

    /// @notice Lets a contributor whose address cannot receive ETH
    /// (e.g. a contract without receive()) send their refund elsewhere.
    function claimRefundTo(uint256 campaignId, address payable to) external nonReentrant validCampaign(campaignId) {
        if (to == address(0)) {
            revert InvalidRecipient();
        }
        _claimRefund(campaignId, to);
    }

    function _claimRefund(uint256 campaignId, address payable to) private {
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
        (bool ok,) = to.call{value:amount}("");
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
            // Effects before interaction (also guarded by nonReentrant)
            c.contributions[account] = 0;
            (bool ok,) = payable(account).call{value:amount}("");
            if (ok) {
                emit Refunded(campaignId, account, amount);
            } else {
                // Failure isolation: restore this contributor's balance and
                // move on, so one rejecting recipient cannot block the batch.
                c.contributions[account] = amount;
                emit RefundFailed(campaignId, account, amount);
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

        // The creator can only take funds if the target was reached.
        // If the deadline passes with the goal unmet, the money belongs
        // to contributors and can only leave through refunds.
        if (c.totalRaised < c.goal) {
            revert GoalNotMet();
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