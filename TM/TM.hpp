#pragma once
typedef struct IUnknown IUnknown; 

#include "BWAPI.h"

#include <fstream>

enum struct WinReason { Eliminated, Crash, Nostart };
enum struct Winner { Self, Enemy };
#define WR WinReason::
#define Wn Winner::
#ifdef BWAPI4
#if _MSC_VER >= 1910
#define _NOEXCEPT noexcept
#endif
using BWAPIPlayer = BWAPI::Player;
using TournamentAction = BWAPI::Tournament::ActionID;
using Unit = BWAPI::Unit;

#elif BWAPI3
typedef BWAPI::Unit* Unit;
#define _NOEXCEPT

typedef BWAPI::Player *BWAPIPlayer;
typedef int TournamentAction;

std::ostream &operator<<(std::ostream &os, const BWAPI::Position &pt) {
	return os << '(' << pt.x() << ',' << pt.y() << ')';
}

#endif

struct TournamentModuleManager;
extern TournamentModuleManager tm;

#ifdef WIN32
#include "Windows.h"
// Assumes no unicode, ASCII only
inline std::string Envvar(const char *var) {
  const unsigned long bufSize = (1 << 15) - 1;
  char buf[bufSize] = { 0 };
  const unsigned ignore = GetEnvironmentVariableA(var, buf, bufSize);
  return std::string(buf);
}
#endif

inline const char *BoolName(const bool b) { return b ? "true" : "false"; }

template <typename T>
void PrintVar(std::ofstream &os, const char *name, const T &var, const char *postfix = "");

template <>
inline void PrintVar<std::string>(std::ofstream &os, const char *name, const std::string &var, const char *postfix) {
  os << "\t\"" << name << "\": \"" << var << "\"" << postfix << "\n";
}

template <typename T>
void PrintVar(std::ofstream &os, const char *name, const T &var, const char *postfix) {
  os << "\t\"" << name << "\": " << var << postfix << "\n";
}

const std::string log_results_file = Envvar("TM_LOG_RESULTS");
const std::string log_frametimes_file = Envvar("TM_LOG_FRAMETIMES");
const std::string log_unit_events_file = Envvar("TM_LOG_UNIT_EVENTS");
const bool allow_user_input = (Envvar("TM_ALLOW_USER_INPUT").compare("1") == 0);
const int speed_override = std::atoi(Envvar("TM_SPEED_OVERRIDE").c_str());
const int time_out_at_frame = std::atoi(Envvar("TM_TIME_OUT_AT_FRAME").c_str());
const int max_no_command_frames = [] { int value = atoi(Envvar("TM_MAX_NO_COMMAND_FRAMES").c_str()); return value == 0 ? 24 * 60 : value; }();

struct TournamentModuleManager {
  TournamentModuleManager() : win_reason(WR Crash), winner(Wn Enemy), num_actions(0), minerals_gathered(0), minerals_spent(0), gas_gathered(0), gas_spent(0), timed_out(false),
      building_score(0), kill_score(0), razing_score(0), unit_score(0), lastCommandFrame(0)
  {

  }

  ~TournamentModuleManager() _NOEXCEPT {
    try {
      writeResults();
    }
    catch (...) {
    }
  }
  void onReset() {
    // If the game is killed, no final results are written; this leaves a file that reports a crash.
    writeResults();
    frametimes.open(log_frametimes_file.c_str());
    frametimes << "frame_count,frame_time_max,frame_time_avg,num_actions,minerals_gathered,minerals_spent,gas_gathered,gas_spent,supply_used,supply_total\n";
	unit_events.open(log_unit_events_file.c_str());
    unit_events << "frame_number,event_type,player_owned,unit_id,unit_type,unit_position\n";

    BWAPI::Broodwar->setLocalSpeed(speed_override);
  }

  template <typename Action>
  static bool onAction(Action action, void *parameter) {
    switch (action) {
    case BWAPI::Tournament::EnableFlag:
      switch (*static_cast<int *>(parameter)) {
      case BWAPI::Flag::CompleteMapInformation:
        return false;
      case BWAPI::Flag::UserInput:
        return allow_user_input;
      default:
        return true;
      }

    case BWAPI::Tournament::LeaveGame:
    case BWAPI::Tournament::SetLatCom:
    case BWAPI::Tournament::SetTextSize:
    case BWAPI::Tournament::SendText:
    case BWAPI::Tournament::Printf:
    case BWAPI::Tournament::SetCommandOptimizationLevel:
      return true;
    default:
      return false;
    }
  }

  void writeResults() const {
    std::ofstream of(log_results_file.c_str());
    if (of.is_open()) {
      of << "{\n";
      PrintVar(of, "is_winner", BoolName(winner == Wn Self), ",");
      PrintVar(of, "is_crashed", BoolName(win_reason == WR Crash || win_reason == WR Nostart), ",");
      PrintVar(of, "is_nostart", BoolName(win_reason == WR Nostart), ",");
      PrintVar(of, "timed_out", BoolName(timed_out), ",");
	  PrintVar(of, "building_score", building_score, ",");
      PrintVar(of, "kill_score", kill_score, ",");
      PrintVar(of, "razing_score", razing_score, ",");
      PrintVar(of, "unit_score", unit_score);
      of << "}";
    }
  }

  void onEnd(bool didWin) {
    if (win_reason != WR Nostart) {
        win_reason = WR Eliminated;
    }
    winner = didWin && !timed_out ? Wn Self : Wn Enemy;
  }

  void onFrame() {
	if (time_out_at_frame > 0 && BWAPI::Broodwar->getFrameCount() >= time_out_at_frame) {
		timed_out = true;
		BWAPI::Broodwar->leaveGame();
		return;
	}
    BWAPIPlayer const self = BWAPI::Broodwar->self();

    building_score = self->getBuildingScore();
    kill_score = self->getKillScore();
    razing_score = self->getRazingScore();
    unit_score = self->getUnitScore();

    const int lastFrameDuration = BWAPI::Broodwar->getLastEventTime();

    if (lastFrameDuration > maxFrameTime) {
      maxFrameTime = lastFrameDuration;
    }
    frameTimeSum += lastFrameDuration;

	// Check executed actions
	for(auto it : self->getUnits()) {
      int id = it->getID();
      lastCommandFrame = max(lastCommandFrame, it->getLastCommandFrame());
      
      std::map<int, BWAPI::Position>::const_iterator it2 = lastCommandPosition.find(id);
      if (it2 != lastCommandPosition.end()) {
        if (lastCommandType[id] != it->getOrder().getID() || it->getTargetPosition() != (*it2).second || (it->getTarget() && it->getTarget()->getID() != lastCommandTarget[id])) {
          ++num_actions;
        }
      }

      lastCommandPosition[id] = it->getTargetPosition();
      if(it->getTarget())
        lastCommandTarget[id] = it->getTarget()->getID();
      lastCommandType[id] = it->getOrder().getID();
    }

    // Only mark the bot as crashed if it did not issue any command at all within 1 minute (default).
    if (lastCommandFrame == 0 && BWAPI::Broodwar->getFrameCount() >= max_no_command_frames) {
        win_reason = WR Nostart;
        BWAPI::Broodwar->leaveGame();
    }

	if (BWAPI::Broodwar->getFrameCount() % 24 == 23) {
      // Write game data to file
      frametimes
        << BWAPI::Broodwar->getFrameCount() + 1 << ","
        << maxFrameTime << ","
        << frameTimeSum / 24.f << ","
        << num_actions << ","
        << BWAPI::Broodwar->self()->gatheredMinerals() - minerals_gathered << ","
        << BWAPI::Broodwar->self()->spentMinerals() - minerals_spent << ","
        << BWAPI::Broodwar->self()->gatheredGas() - gas_gathered << ","
        << BWAPI::Broodwar->self()->spentGas() - gas_spent  << ","
        << BWAPI::Broodwar->self()->supplyUsed() << ","
        << BWAPI::Broodwar->self()->supplyTotal()
        << "\n" << std::flush;

      // Reset variables
      frameTimeSum = 0, maxFrameTime = 0;
      num_actions = 0;
      minerals_gathered = BWAPI::Broodwar->self()->gatheredMinerals();
      minerals_spent = BWAPI::Broodwar->self()->spentMinerals();
      gas_gathered = BWAPI::Broodwar->self()->gatheredGas();
      gas_spent = BWAPI::Broodwar->self()->spentGas();
    }
  }

  void onUnitComplete(Unit unit) {
	  if (unit->getPlayer()->getType() != BWAPI::PlayerTypes::Player) {
		  return;
	  }
	  logUnitEvent(unit, "unitComplete");
  }

  void logUnitEvent(const Unit unit, std::string eventName) {
	  unit_events
		  << BWAPI::Broodwar->getFrameCount() + 1 << ","
		  << eventName << ","
		  << BoolName(unit->getPlayer() == BWAPI::Broodwar->self()) << ","
		  << unit->getID() << ","
		  << unit->getType().getName() << ","
		  << "\"" << unit->getPosition() << "\""
		  << "\n"
		  << std::flush;
  }

  void onUnitCreate(Unit unit) {
	  if (unit->getPlayer()->getType() != BWAPI::PlayerTypes::Player) {
		  return;
	  }
	  logUnitEvent(unit, "unitCreate");
  }

  void onUnitDestroy(Unit unit) {
	  logUnitEvent(unit, "unitDestroy");
  }

  void onUnitMorph(Unit unit) {
	  logUnitEvent(unit, "unitMorph");
  }

  void onUnitRenegade(Unit unit) { 
	  logUnitEvent(unit, "unitRenegade");
  }

  void onUnitShow(Unit unit) { 
	  if (unit->getPlayer() == BWAPI::Broodwar->self() || unit->getPlayer()->getType() != BWAPI::PlayerTypes::Player) {
		  return;
	  }
	  logUnitEvent(unit, "unitShow");
  }

  void onUnitHide(Unit unit) { 
	  if (unit->getPlayer() == BWAPI::Broodwar->self() || unit->getPlayer()->getType() != BWAPI::PlayerTypes::Player) {
		  return;
	  }
	  logUnitEvent(unit, "unitHide");
  }

  WinReason win_reason;
  Winner winner;
  bool timed_out;
  int building_score;
  int kill_score;
  int razing_score;
  int unit_score;
  std::ofstream frametimes;
  std::ofstream unit_events;
  int lastCommandFrame;
  int maxFrameTime;
  int frameTimeSum;
  int num_actions;
  int minerals_gathered;
  int minerals_spent;
  int gas_gathered;
  int gas_spent;
  std::map<int, BWAPI::Position> lastCommandPosition;
  std::map<int, int> lastCommandTarget;
  std::map<int, int> lastCommandType;

  struct TournamentModule : BWAPI::TournamentModule {
    bool onAction(TournamentAction action, void *parameter) override {
      return tm.onAction(action, parameter);
    }
    void onFirstAdvertisement() override {}
  };

  TournamentModule *mod;

  struct TournamentBot : BWAPI::AIModule {
    void onStart() override { tm.onReset(); }
    void onFrame() override { tm.onFrame(); }
    void onEnd(bool didWin) override { tm.onEnd(didWin); }

	void onUnitComplete(Unit unit) { tm.onUnitComplete(unit); }
	void onUnitCreate(Unit unit) { tm.onUnitCreate(unit); }
	void onUnitDestroy(Unit unit) { tm.onUnitDestroy(unit); }
	void onUnitMorph(Unit unit) { tm.onUnitMorph(unit); }
	void onUnitRenegade(Unit unit) { tm.onUnitRenegade(unit); }
	void onUnitShow(Unit unit) { tm.onUnitShow(unit); }
	void onUnitHide(Unit unit) { tm.onUnitHide(unit); }
  };

  TournamentBot *bot;
};
