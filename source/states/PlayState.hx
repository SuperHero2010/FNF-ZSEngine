package states;

import backend.Highscore;
import backend.StageData;
import backend.WeekData;
import backend.Song;
import backend.Rating;
import backend.MemoryUtil;
import backend.PsychCamera;

import haxe.ds.IntMap;
import haxe.Timer;
import haxe.ds.Vector;

import flixel.FlxBasic;
import flixel.FlxObject;
import flixel.FlxSubState;
import flixel.util.FlxSort;
import flixel.util.FlxStringUtil;
import flixel.util.FlxSave;
import flixel.input.keyboard.FlxKey;
import flixel.animation.FlxAnimationController;
import lime.utils.Assets;
import openfl.utils.Assets as OpenFlAssets;
import openfl.events.KeyboardEvent;
import haxe.Json;

import cutscenes.DialogueBoxPsych;

import states.StoryMenuState;
import states.FreeplayState;
import states.editors.ChartingState;
import states.editors.CharacterEditorState;

import substates.PauseSubState;
import substates.GameOverSubstate;
import options.OptimizeSettingsSubState;

#if !flash
import flixel.addons.display.FlxRuntimeShader;
import openfl.filters.BitmapFilter;
import openfl.filters.ShaderFilter;
#end

import shaders.ErrorHandledShader;
import shaders.WiggleEffect;
import shaders.PulseEffect;
import shaders.ChromaticAberrationEffect;
import shaders.Effect;

import objects.VideoSprite;
import objects.Note.EventNote;
import objects.Note.CastNote;
import objects.*;
import haxe.ds.ArraySort;
import states.stages.*;
import states.stages.objects.*;

#if LUA_ALLOWED
import psychlua.*;
import debug.LuaDebugger;
#else
import psychlua.LuaUtils;
import psychlua.HScript;
import debug.LuaDebugger;
#end

#if HSCRIPT_ALLOWED
import psychlua.HScript.HScriptInfos;
import crowplexus.iris.Iris;
import crowplexus.hscript.Expr.Error as IrisError;
import crowplexus.hscript.Printer;
import debug.HaxeDebugger;
#end

#if ZS_ALLOWED
import zsscript.ZSTranspiler;
import debug.ZSDebugger;
#end

/**
 * This is where all the Gameplay stuff happens and is managed
 *
 * here's some useful tips if you are making a mod in source:
 *
 * If you want to add your stage to the game, copy states/stages/Template.hx,
 * and put your stage code there, then, on PlayState, search for
 * "switch (curStage)", and add your stage to that list.
 *
 * If you want to code Events, you can either code it on a Stage file or on PlayState, if you're doing the latter, search for:
 *
 * "function eventPushed" - Only called *one time* when the game loads, use it for precaching events that use the same assets, no matter the values
 * "function eventPushedUnique" - Called one time per event, use it for precaching events that uses different assets based on its values
 * "function eventEarlyTrigger" - Used for making your event start a few MILLISECONDS earlier
 * "function triggerEvent" - Called when the song hits your event's timestamp, this is probably what you were looking for
**/
class PlayState extends MusicBeatState
{
	public static var STRUM_X = 42;
	public static var STRUM_X_MIDDLESCROLL = -278;

	public static var ratingStuff:Array<Dynamic> = [
		['You Suck!', 0.2], //From 0% to 19%
		['Shit', 0.4], //From 20% to 39%
		['Bad', 0.5], //From 40% to 49%
		['Bruh', 0.6], //From 50% to 59%
		['Meh', 0.69], //From 60% to 68%
		['Nice', 0.7], //69%
		['Good', 0.8], //From 70% to 79%
		['Great', 0.9], //From 80% to 89%
		['Sick!', 1], //From 90% to 99%
		['Perfect!!', 1] //The value on this one isn't used actually, since Perfect is always "1"
	];

	//event variables
	private var isCameraOnForcedPos:Bool = false;

	public var boyfriendMap:Map<String, Character> = new Map<String, Character>();
	public var dadMap:Map<String, Character> = new Map<String, Character>();
	public var gfMap:Map<String, Character> = new Map<String, Character>();

	#if HSCRIPT_ALLOWED
	public var hscriptArray:Array<HScript> = [];
	#end

	public var BF_X:Float = 770;
	public var BF_Y:Float = 100;
	public var DAD_X:Float = 100;
	public var DAD_Y:Float = 100;
	public var GF_X:Float = 400;
	public var GF_Y:Float = 130;

	public var songSpeedTween:FlxTween;
	public var songSpeed(default, set):Float = 1;
	public var songSpeedType:String = "multiplicative";
	public var noteKillOffset:Float = 350;

	public var playbackRate(default, set):Float = 1;

	public var boyfriendGroup:FlxSpriteGroup;
	public var dadGroup:FlxSpriteGroup;
	public var gfGroup:FlxSpriteGroup;
	public static var curStage:String = '';
	public static var stageUI(default, set):String = "normal";
	public static var uiPrefix:String = "";
	public static var uiPostfix:String = "";
	public static var isPixelStage(get, never):Bool;

	public static var loaded:Bool = false;

	@:noCompletion
	static function set_stageUI(value:String):String
	{
		uiPrefix = uiPostfix = "";
		if (value != "normal")
		{
			uiPrefix = value.split("-pixel")[0].trim();
			if (value == "pixel" || value.endsWith("-pixel")) uiPostfix = "-pixel";
		}
		return stageUI = value;
	}

	@:noCompletion
	static function get_isPixelStage():Bool
		return stageUI == "pixel" || stageUI.endsWith("-pixel");

	public static var SONG:SwagSong = null;
	public static var isStoryMode:Bool = false;
	public static var storyWeek:Int = 0;
	public static var storyPlaylist:Array<String> = [];
	public static var storyDifficulty:Int = 1;

	public var spawnTime:Float = 2000;

	public var reversedSide:Bool = ClientPrefs.data.reversedSide;

	public var inst:FlxSound = new FlxSound();
	public var vocals:FlxSound = new FlxSound();
	public var opponentVocals:FlxSound = new FlxSound();

	public var dad:Character = null;
	public var gf:Character = null;
	public var boyfriend:Character = null;

	public var notes:NoteGroup;
	private var skipNotes:NoteGroup;
	public var unspawnNotes:Array<Dynamic> = [];
	public var unspawnSustainNotes:Array<Dynamic> = [];
	public var eventNotes:Array<EventNote> = [];

	public var camFollow:FlxObject;
	private static var prevCamFollow:FlxObject;

	public var bfVocal:Bool = false; // a.k.a. legacy voices
	public var opVocal:Bool = false;

	public var strumLineNotes:FlxTypedGroup<StrumNote> = new FlxTypedGroup<StrumNote>();
	public var opponentStrums:FlxTypedGroup<StrumNote> = new FlxTypedGroup<StrumNote>();
	public var playerStrums:FlxTypedGroup<StrumNote> = new FlxTypedGroup<StrumNote>();
	public var grpNoteSplashes:FlxTypedGroup<NoteSplash> = new FlxTypedGroup<NoteSplash>();

	public var skipGhostNotes:Bool = ClientPrefs.data.skipGhostNotes;
	public var ghostDensity:Bool = ClientPrefs.data.ghostDensity;
	public var ghostNotesCaught:Int = 0;

	public var camZooming:Bool = false;
	private var usingBopIntervalEvent:Bool = false;
	public var camZoomingMult:Float = 1;
	public var camZoomingDecay:Float = 1;
	private var curSong:String = "";
	public var camZoomingInterval:Int = 4;

	public var gfSpeed:Int = 1;
	public var health(default, set):Float = 1;
	public var hitHealth:Float = ClientPrefs.data.hitHealth;
	public var missHealth:Float = ClientPrefs.data.missHealth;
	public var maxHealth:Float = ClientPrefs.data.maxHealth;
	public var healthDrain:Bool = ClientPrefs.data.healthDrain;
	public var drain:Float = ClientPrefs.data.drain;
	public var maxDrain:Float = ClientPrefs.data.maxDrain;
	public var drainMultiplier:Float = 1;
	public var combo:Int = 0;

	public var playerNotes:Int = 0;
	public var opponentNotes:Int = 0;

	public var healthBar:Bar;
	public var timeBar:Bar;
	public var desyncMusicBar:Array<FlxBar> = [];
	var songPercent:Float = 0;

	public var luaDebugger:Bool = ClientPrefs.data.luaDebugger;
	public var haxeDebugger:Bool = ClientPrefs.data.haxeDebugger;
	public var zsDebugger:Bool = ClientPrefs.data.zsDebugger;

	public var ratingsData:Array<Rating> = Rating.loadDefault();

	private var generatedMusic:Bool = false;
	public var endingSong:Bool = false;
	public var startingSong:Bool = false;
	private var updateTime:Bool = true;
	public static var changedDifficulty:Bool = false;
	public static var chartingMode:Bool = false;

	// Gameplay settings
	public var healthGain:Float = 1;
	public var healthLoss:Float = 1;

	public var guitarHeroSustains:Bool = ClientPrefs.data.guitarHeroSustains;
	public var instakillOnMiss:Bool = false;
	public var cpuControlled:Bool = false;
	public var practiceMode:Bool = false;
	public var pressMissDamage:Float = 0.05;

	public var showInfoType:String = ClientPrefs.data.showInfoType;

	// Information
	var changeInfo:Bool = false;
	var debugInfos:Bool = false;
	var columnIndex:Int = 0;
	var columns:Int = 0;

	// NPS
	var npsTime = 0;
	var npsMod = false;
	var bothNpsAdd = false;
	var nps = new IntMap<Float>();
	var opNps = new IntMap<Float>();
	var bfNpsVal = 0.0;
	var opNpsVal = 0.0;
	var bfNpsMax = 0.0;
	var opNpsMax = 0.0;
	var totalNpsVal = 0.0;
	var totalNpsMax = 0.0;
	var npsControlled = 0;
	var bfNpsAdd = 0.0;
	var opNpsAdd = 0.0;
	var bfSideHit = 0.0;
	var opSideHit = 0.0;
	var npsHoldTime = 0.0;
	var npsHoldTimer = new FlxTimer();
	var npsHoldTimerWorked = false;

	// H-Slice optimization settings
	var processFirst:Bool = ClientPrefs.data.processFirst;
	var showNotes:Bool = ClientPrefs.data.showNotes;
	var showAfter:Bool = ClientPrefs.data.showAfter;
	var keepNotes:Bool = ClientPrefs.data.keepNotes;
	var sortNotes:String = ClientPrefs.data.sortNotes;
	var fastSort:Bool = ClientPrefs.data.fastSort;
	var spawnNoteEvent:Bool = ClientPrefs.data.spawnNoteEvent;
	var noteHitPreEvent:Bool = ClientPrefs.data.noteHitPreEvent;
	var noteHitEvent:Bool = ClientPrefs.data.noteHitEvent;
	var noteHitStage:Bool = ClientPrefs.data.noteHitStage;
	var betterRecycle:Bool = ClientPrefs.data.betterRecycle;
	var limitNotes:Int = ClientPrefs.data.limitNotes;
	var hideOverlapped:Float = ClientPrefs.data.hideOverlapped;
	var skipSpawnNote:Bool = ClientPrefs.data.skipSpawnNote;
	var bulkSkip:Bool = ClientPrefs.data.bulkSkip;
	var breakTimeLimit:Bool = ClientPrefs.data.breakTimeLimit;
	var optimizeSpawnNote:Bool = ClientPrefs.data.optimizeSpawnNote;

	// H-Slice note processing variables
	var totalCnt:Int = 0;
	var limitCount:Int = 0;
	var shownCnt:Int = 0;
	var targetNote:Note;
	var fixedPosition:Float = 0;
	var canBeHit:Bool = false;
	var tooLate:Bool = false;
	var noteJudge:Bool = false;
	var timeLimit:Bool = false;
	var isCanPass:Bool = false;
	var castHold:Bool = false;
	var castMust:Bool = false;
	var dunceNote:Note;
	var strumGroup:FlxTypedGroup<StrumNote>;
	var availNoteData:Int = 0;
	public var timeout:Float = ClientPrefs.data.nanoPosition ? CoolUtil.getNanoTime() : Timer.stamp();
	var shownTime:Float = 0;
	var shownRealTime:Float = 0;
	var currSus:Array<Bool> = [];
	var prevSus:Array<Bool> = [];
	var lDist:Array<Float> = [];
	var dist:Array<Float> = [];
	var iDist:Array<Float> = [];
	var showAgain:Bool = false;
	var safeTime:Float = 0;
	var enableSplash:Bool = false;
	var splashMoment:Array<Int> = [0, 0, 0, 0, 0, 0, 0, 0];
	var splashUsing:Array<Array<NoteSplash>> = [];
	var splashCount:Int = ClientPrefs.data.splashCount == -1 ? 2147483647 : ClientPrefs.data.splashCount;
	var animationMoment:Array<Int> = [0, 0, 0, 0, 0, 0, 0, 0];
	var animationCallCount:Int = ClientPrefs.data.animationCallCount == -1 ? 2147483647 : ClientPrefs.data.animationCallCount;
	var eventCallCount:Int = ClientPrefs.data.eventCallCount == -1 ? 2147483647 : ClientPrefs.data.eventCallCount;
	var eventsCalledThisFrame:Int = 0;
	var lastSongSpeed:Float = 1;
	var nanoPosition:Bool = ClientPrefs.data.nanoPosition;
	var isDisplay:Bool = false;
	var sortingWay:Int = 0;

	var noteUpdateJudge:Bool = false;
	var noteDataInfo:Int = 0;
	var processedReal:Int = 0;
	var processedRealTimer:Float = 0;
	var processedRealElapsed:Float = 0;
	var skipResult:Dynamic = null;
	var loopVector:Vector<Note> = new Vector(2, new Note(0, 0));
	var skipArray:Array<Dynamic> = [];
	var skipAnim:Vector<Bool> = new Vector(3, false);
	var skipHitSearch:Int;
	var sortOrder:Bool = false;
	var altAnim:String;
	var curSec:SwagSection;
	var holdTime:Float = Conductor.stepCrochet / 1000;
	var canAnim:Vector<Bool> = new Vector(3, true);
	var animTarget:Int = 0;
	var isNullNote:Bool = false;

	// Skip system variables
	var currentId:Int = 0;
	var skipHit:Int = 0;
	var skipCnt:Float = 0;
	var skipBf:Float = 0;
	var skipOp:Float = 0;
	var skipTimeOut:Float = 0;
	var skipTotalCnt:Float = 0;
	var skipMax:Float = 0;
	var skipOpCNote:CastNote;
	var skipBfCNote:CastNote;
	var skipNoteSplash:Note = new Note(0, 0);
	var spawnBPM:Float = 100;
	var skipNoteFrom:CastNote;
	var skipNoteData:Int;
	var rangeCastHold:Bool;
	var rangeCastMust:Bool;
	var rangeLane:Int;
	var firstId:Int;
	var lastId:Int;
	var middleId:Int;
	var middleNote:CastNote;
	var bulkSkipCount:Float;
	var noteInterval:Float;
	var spamNotes:Array<SpamNoteData> = [];

	// H-Slice debug/info variables
	var susplashMap:Array<Dynamic> = [];
	var loadTime:Float = 0;
	var loadNoteTime:Float = 0;
	var syncTime:Float = 0;
	var parsedNotes:Int = 0;
	var prevStrumTime:Float = 0;
	var enableHoldSplash:Bool = false;
	var infoTxt:FlxText = new FlxText(0, 0, FlxG.width, "");

	public var botplaySine:Float = 0;
	public var botplayTxt:FlxText;

	//i added it back. happy now, mr superhero? - Jordan Santiago
	//Ok. Thanks - SuperHero2010
	public var cpuHitNotes:Bool = ClientPrefs.data.cpuHitNotes;

	public var iconP1:HealthIcon;
	public var iconP2:HealthIcon;
	public var camHUD:FlxCamera;
	public var camGame:FlxCamera;
	public var camOther:FlxCamera;
	public var cameraSpeed:Float = 1;

	public var songScore:Int = 0;
	public var botSongScore:Int = 0;
	public var songHits:Int = 0;
	public var songMisses:Int = 0;
	public var scoreTxt:FlxText;
	var timeTxt:FlxText;
	var scoreTxtTween:FlxTween;

	public static var campaignScore:Int = 0;
	public static var campaignMisses:Int = 0;
	public static var seenCutscene:Bool = false;
	public static var deathCounter:Int = 0;

	public var defaultCamZoom:Float = 1.05;

	// how big to stretch the pixel art assets
	public static var daPixelZoom:Float = 6;
	private var singAnimations:Array<String> = ['singLEFT', 'singDOWN', 'singUP', 'singRIGHT'];

	public var inCutscene:Bool = false;
	public var skipCountdown:Bool = false;
	var songLength:Float = 0;

	public var boyfriendCameraOffset:Array<Float> = null;
	public var opponentCameraOffset:Array<Float> = null;
	public var girlfriendCameraOffset:Array<Float> = null;

	#if DISCORD_ALLOWED
	// Discord RPC variables
	var storyDifficultyText:String = "";
	var detailsText:String = "";
	var detailsPausedText:String = "";
	#end

	//Achievement shit
	var keysPressed:Array<Int> = [];
	var boyfriendIdleTime:Float = 0.0;
	var boyfriendIdled:Bool = false;

	// Lua shit
	public static var instance:PlayState;
	public static var inPlayState:Bool = false;

	#if LUA_ALLOWED
	public var luaArray:Array<FunkinLua> = [];
	public var wiggleMap:Map<String, WiggleEffect> = new Map<String, WiggleEffect>();
	#end

	// Shaders
	public var shaderEnabled:Bool = ClientPrefs.data.shaders;
	public static var masterPulse:PulseEffect;
	var allowDisable:Bool = false;
	var allowDisableAt:Int = 0;
	public var shaderUpdates:Array<Float->Void> = [];

	#if !flash
	public var camGameShaders:Array<CameraStackShader> = [];
	public var camHUDShaders:Array<CameraStackShader> = [];
	public var camOtherShaders:Array<CameraStackShader> = [];
	#end

	#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
	private var luaDebugGroup:FlxTypedGroup<psychlua.DebugLuaText>;
	#end
	public var introSoundsSuffix:String = '';

	// Less laggy controls
	private var keysArray:Array<String>;
	public var songName:String;

	// Callbacks for stages
	public var startCallback:Void->Void = null;
	public var endCallback:Void->Void = null;

	private static var _lastLoadedModDirectory:String = '';
	public static var nextReloadAll:Bool = false;

	private var globalElapsed:Float = 0;

	var thresholdTime:Float = ClientPrefs.data.syncThreshold;
	var desyncCount:Float = 0;
	var desyncTimes:Vector<Float> = new Vector(3, 0.0);

	// Debug Info variables (new only)
	var updateMaxSteps:Int = 0;
	var bopRatio:Float = 0;
	var numberDelimit:Bool = ClientPrefs.data.numberFormat;

	// Video variables
	#if desktop
	var elapsedNano:Float = 0;
	var frameCount:Int = 0;
	#end

	// Popup variables
	var popUpDebug:Vector<Int> = new Vector(4, 0);
	var popUpAlive:Int = 0;
	var showPopups:Bool = true;

	// Hit Management
	var hit:Int = 0;
	var globalNoteHit:Bool = false;
	var globalFrameHit:Bool = false;
	var opHit:Bool = false;
	var bfHit:Bool = false;

	// Animation variables for doAnim
	var char:Character;
	var animCheck:String;
	var animToPlay:String;

	// CoolUtil shortcuts
	var toBool = CoolUtil.bool;
	var toInt = CoolUtil.int;
	var numFormat = CoolUtil.floatToStringPrecision;
	var fillNum = CoolUtil.fillNumber;
	var formatD = CoolUtil.formatMoney;

	function hex2bin(hex:String):String {
		var binary:String = '';
		for (i in 0...hex.length) {
			var digit:Int = Std.parseInt('0x' + hex.charAt(i));
			binary += StringTools.hex(digit, 4);
		}
		return binary;
	}

	function revStr(str:String):String {
		var result = '';
		for (i in 0...str.length) result += str.charAt(str.length - 1 - i);
		return result;
	}

	override function getBeatsOnSection():Null<Float> {
		var val:Null<Float> = 4;
		if (SONG.notes[curSection] != null) {
			val = SONG.notes[curSection].sectionBeats;
			if (val <= 0) val = 4;
		}
		return val;
	}

	private function doAnim(objectNote:Note, mustHit:Bool = false) {
		isNullNote = objectNote == null;

		if (isNullNote) char = mustHit ? boyfriend : dad;
		else char = objectNote.gfNote ? gf : objectNote.mustPress ? boyfriend : dad;

		animTarget = if (char == dad) 0;
				else if (char == boyfriend) 1;
				else if (char == gf) 2;
				else -1;

		if (animTarget == -1) return;

		if (char != null)
		{
			if (canAnim[animTarget]) {
				if (!isNullNote) {
					altAnim = objectNote.animSuffix;
					animCheck = objectNote.gfNote ? 'cheer' : 'hey';
					animToPlay = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length-1, objectNote.noteData)))];
				} else {
					animToPlay = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length-1, FlxG.random.int(0, 4))))];
				}

				if (curSec != null) {
					if (curSec.altAnim && !curSec.gfSection)
						altAnim = '-alt';
				} else if (altAnim != '') altAnim = '';

				char.playAnim(animToPlay + altAnim, true);
				char.holdTimer = 0;

				if (!isNullNote && objectNote.noteType == 'Hey!') {
					if (char.animOffsets.exists(animCheck)) {
						char.playAnim(animCheck, true);
						char.specialAnim = true;
						char.heyTimer = 0.6;
					}
				}

				canAnim[animTarget] = false;
			}
		}
	}

	function checkSync() {
		desyncTimes[0] = FlxG.sound.music.time - Conductor.songPosition;
		if (vocals != null) desyncTimes[1] = vocals.time - Conductor.songPosition;
		if (opponentVocals != null) desyncTimes[2] = opponentVocals.time - Conductor.songPosition;

		for (value in desyncTimes) if (Math.abs(value) > thresholdTime * playbackRate) resyncVocals();
	}

	function resyncVocals():Void
	{
		if (finishTimer != null)
			return;

		desyncCount++;
		// trace('resynced vocals at ' + Math.floor(Conductor.songPosition));

		FlxG.sound.music.play();
		if (FlxG.sound.music.volume == 0) {
			FlxG.sound.music.volume = ClientPrefs.data.bgmVolume;
		}
		#if FLX_PITCH FlxG.sound.music.pitch = playbackRate; #end
		Conductor.songPosition = FlxG.sound.music.time + Conductor.offset;

		var checkVocals = [vocals, opponentVocals];
		for (voc in checkVocals)
		{
			if (voc == null) continue;
			if (FlxG.sound.music.time < voc.length)
			{
				voc.time = FlxG.sound.music.time;
				#if FLX_PITCH voc.pitch = playbackRate; #end
				voc.play();
			} else voc.pause();
		}
	}

	#if ZS_ALLOWED
	public var zsScript:Bool = ClientPrefs.data.zsScript;
	#end

	override public function create()
	{
		//trace('Playback Rate: ' + playbackRate);
		_lastLoadedModDirectory = Mods.currentModDirectory;
		Paths.clearStoredMemory();
		if(nextReloadAll)
		{
			Paths.clearUnusedMemory();
			Language.reloadPhrases();
		}
		nextReloadAll = false;

		startCallback = startCountdown;
		endCallback = endSong;

		// for lua
		instance = this;
		inPlayState = true;

		PauseSubState.songName = null; //Reset to default
		playbackRate = ClientPrefs.getGameplaySetting('songspeed');

		keysArray = [
			'note_left',
			'note_down',
			'note_up',
			'note_right'
		];

		if(FlxG.sound.music != null)
			FlxG.sound.music.stop();

		// Gameplay settings
		healthGain = ClientPrefs.getGameplaySetting('healthgain');
		healthLoss = ClientPrefs.getGameplaySetting('healthloss');
		instakillOnMiss = ClientPrefs.getGameplaySetting('instakill');
		practiceMode = ClientPrefs.getGameplaySetting('practice');
		cpuControlled = ClientPrefs.getGameplaySetting('botplay') || !showNotes;
		drainMultiplier = ClientPrefs.getGameplaySetting('drainMultiplier');

		// H-Slice sorting initialization
		sortingWay = OptimizeSettingsSubState.SORT_PATTERN.indexOf(sortNotes);

		// var gameCam:FlxCamera = FlxG.camera;
		camGame = initPsychCamera();
		camHUD = new PsychCamera();
		camOther = new PsychCamera();
		camHUD.bgColor.alpha = 0;
		camOther.bgColor.alpha = 0;

		FlxG.cameras.add(camHUD, false);
		FlxG.cameras.add(camOther, false);

		persistentUpdate = true;
		persistentDraw = true;

		// Initialize arrays for Debug Info
		susplashMap.resize(8);
		for (i in 0...8) susplashMap[i] = {holding: false};

		Conductor.mapBPMChanges(SONG);
		Conductor.bpm = SONG.bpm;

		#if DISCORD_ALLOWED
		// String that contains the mode defined here so it isn't necessary to call changePresence for each mode
		storyDifficultyText = Difficulty.getString();

		if (isStoryMode)
			detailsText = "Story Mode: " + WeekData.getCurrentWeek().weekName;
		else
			detailsText = "Freeplay";

		// String for when the game is paused
		detailsPausedText = "Paused - " + detailsText;
		#end

		GameOverSubstate.resetVariables();
		songName = Paths.formatToSongPath(SONG.song);
		if(SONG.stage == null || SONG.stage.length < 1)
			SONG.stage = StageData.vanillaSongStage(Paths.formatToSongPath(Song.loadedSongName));

		curStage = SONG.stage;

		var stageData:StageFile = StageData.getStageFile(curStage);
		defaultCamZoom = stageData.defaultZoom;

		stageUI = "normal";
		if (stageData.stageUI != null && stageData.stageUI.trim().length > 0)
			stageUI = stageData.stageUI;
		else if (stageData.isPixelStage == true) //Backward compatibility
			stageUI = "pixel";

		BF_X = stageData.boyfriend[0];
		BF_Y = stageData.boyfriend[1];
		GF_X = stageData.girlfriend[0];
		GF_Y = stageData.girlfriend[1];
		DAD_X = stageData.opponent[0];
		DAD_Y = stageData.opponent[1];

		if(stageData.camera_speed != null)
			cameraSpeed = stageData.camera_speed;

		boyfriendCameraOffset = stageData.camera_boyfriend;
		if(boyfriendCameraOffset == null) //Fucks sake should have done it since the start :rolling_eyes:
			boyfriendCameraOffset = [0, 0];

		opponentCameraOffset = stageData.camera_opponent;
		if(opponentCameraOffset == null)
			opponentCameraOffset = [0, 0];

		girlfriendCameraOffset = stageData.camera_girlfriend;
		if(girlfriendCameraOffset == null)
			girlfriendCameraOffset = [0, 0];

		boyfriendGroup = new FlxSpriteGroup(BF_X, BF_Y);
		dadGroup = new FlxSpriteGroup(DAD_X, DAD_Y);
		gfGroup = new FlxSpriteGroup(GF_X, GF_Y);

		switch (curStage)
		{
			case 'stage': new StageWeek1(); 			//Week 1
			case 'spooky': new Spooky();				//Week 2
			case 'philly': new Philly();				//Week 3
			case 'limo': new Limo();					//Week 4
			case 'mall': new Mall();					//Week 5 - Cocoa, Eggnog
			case 'mallEvil': new MallEvil();			//Week 5 - Winter Horrorland
			case 'school': new School();				//Week 6 - Senpai, Roses
			case 'schoolEvil': new SchoolEvil();		//Week 6 - Thorns
			case 'tank': new Tank();					//Week 7 - Ugh, Guns, Stress
			case 'phillyStreets': new PhillyStreets(); 	//Weekend 1 - Darnell, Lit Up, 2Hot
			case 'phillyBlazin': new PhillyBlazin();	//Weekend 1 - Blazin
		}
		if(isPixelStage) introSoundsSuffix = '-pixel';

		#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
		luaDebugGroup = new FlxTypedGroup<psychlua.DebugLuaText>();
		luaDebugGroup.cameras = [camOther];
		add(luaDebugGroup);
		#end

		columns = showInfoType == "Debug Info" ? 7 : 2;

		changeInfo = switch (showInfoType) {
			case "Debug Info", "Song Info": true;
			default: false;
		}

		if (showInfoType == "Music Sync Info") {
			var barCnt:Int = 1 + toInt(bfVocal) + toInt(opVocal);

			var colorArray:Array<Int> = [
				0xffffffff, // Inst
				boyfriend != null ? 0xff000000 | boyfriend.healthColorArray[0] << 16 | boyfriend.healthColorArray[1] << 8 | boyfriend.healthColorArray[2] : 0xff2080f0, // Bf
				      dad != null ? 0xff000000 |       dad.healthColorArray[0] << 16 |       dad.healthColorArray[1] << 8 |       dad.healthColorArray[2] : 0xff9040b0 // Dad
			];

			for (index in 0...barCnt) {
				var bar = new FlxBar(
					0, 0,
					FlxBarFillDirection.LEFT_TO_RIGHT,
					Std.int(FlxG.width / 4), 24,
					null, 'Sync $index',
					-thresholdTime, thresholdTime
				).createFilledBar(
					FlxColor.fromInt(0x7f7f7f7f),
					FlxColor.fromInt(colorArray[index]),
					true, 0x7f000000
				);
				bar.numDivisions = 1000;
				bar.screenCenter();
				bar.y += 216 + (index - barCnt + 1) * 32;
				desyncMusicBar.push(bar);
				uiGroup.add(bar);
			}
		}

		if (!stageData.hide_girlfriend)
		{
			if(SONG.gfVersion == null || SONG.gfVersion.length < 1) SONG.gfVersion = 'gf'; //Fix for the Chart Editor
			gf = new Character(0, 0, SONG.gfVersion);
			startCharacterPos(gf);
			gfGroup.scrollFactor.set(0.95, 0.95);
			gfGroup.add(gf);
		}

		dad = new Character(0, 0, SONG.player2);
		startCharacterPos(dad, true);
		dadGroup.add(dad);

		boyfriend = new Character(0, 0, SONG.player1, true);
		startCharacterPos(boyfriend);
		boyfriendGroup.add(boyfriend);

		if(stageData.objects != null && stageData.objects.length > 0)
		{
			var list:Map<String, FlxSprite> = StageData.addObjectsToState(stageData.objects, !stageData.hide_girlfriend ? gfGroup : null, dadGroup, boyfriendGroup, this);
			for (key => spr in list)
				if(!StageData.reservedNames.contains(key))
					variables.set(key, spr);
		}
		else
		{
			add(gfGroup);
			add(dadGroup);
			add(boyfriendGroup);
		}

		// "SCRIPTS FOLDER" SCRIPTS
		#if (LUA_ALLOWED || HSCRIPT_ALLOWED || ZS_ALLOWED)
		if (luaDebugger) {
			LuaDebugger.enabled = true;
			LuaDebugger.logToFile = true;
			LuaDebugger.log('=== STARTING SCRIPT LOADING ===', "INFO");
		}
		else {
			LuaDebugger.enabled = false;
			LuaDebugger.logToFile = false;
		}

		if (haxeDebugger) {
			HaxeDebugger.enabled = true;
			HaxeDebugger.logToFile = true;
			HaxeDebugger.log('=== STARTING SCRIPT LOADING ===', "INFO");
		}
		else {
			HaxeDebugger.enabled = false;
			HaxeDebugger.logToFile = false;
		}

		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'scripts/'))
			for (file in FileSystem.readDirectory(folder))
			{
				#if LUA_ALLOWED
				if (file.toLowerCase().endsWith('.lua')) {
					if (luaDebugger) {
						LuaDebugger.logLua(folder + file, 'Loading script', "INFO");
						var luaScript = new FunkinLua(folder + file);
						LuaDebugger.enableDebugMode(luaScript);
					}
					else new FunkinLua(folder + file);
				}
				#end
				#if HSCRIPT_ALLOWED
				if (file.toLowerCase().endsWith('.hx')) {
					if (haxeDebugger) {
						HaxeDebugger.logScript(folder + file, 'Loading script', "INFO");
						HaxeDebugger.testHxScript(folder + file);
						var hscript = initHScript(folder + file);
						HaxeDebugger.enableTraceCapture(hscript, folder + file);
					}
					else initHScript(folder + file);
				}
				#end
				#if ZS_ALLOWED
				if (file.toLowerCase().endsWith('.zs') && zsScript)
					loadZSScript(folder + file);
				#end
			}
		#end

		var camPos:FlxPoint = FlxPoint.get(girlfriendCameraOffset[0], girlfriendCameraOffset[1]);
		if(gf != null)
		{
			camPos.x += gf.getGraphicMidpoint().x + gf.cameraPosition[0];
			camPos.y += gf.getGraphicMidpoint().y + gf.cameraPosition[1];
		}

		if(dad.curCharacter.startsWith('gf')) {
			dad.setPosition(GF_X, GF_Y);
			if(gf != null)
				gf.visible = false;
		}

		#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
		// STAGE SCRIPTS
		#if LUA_ALLOWED startLuasNamed('stages/' + curStage + '.lua'); #end
		#if HSCRIPT_ALLOWED startHScriptsNamed('stages/' + curStage + '.hx'); #end

		// CHARACTER SCRIPTS
		if(gf != null) startCharacterScripts(gf.curCharacter);
		startCharacterScripts(dad.curCharacter);
		startCharacterScripts(boyfriend.curCharacter);
		#end

		uiGroup = new FlxSpriteGroup();
		comboGroup = new FlxSpriteGroup();
		noteGroup = new FlxTypedGroup<FlxBasic>();
		add(comboGroup);
		add(uiGroup);
		add(noteGroup);

		Conductor.songPosition = -Conductor.crochet * 5 + Conductor.offset;
		var showTime:Bool = (ClientPrefs.data.timeBarType != 'Disabled');
		timeTxt = new FlxText(STRUM_X + (FlxG.width / 2) - 248, 19, 400, "", 32);
		timeTxt.setFormat(Paths.font("vcr.ttf"), 32, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		timeTxt.scrollFactor.set();
		timeTxt.alpha = 0;
		timeTxt.borderSize = 2;
		timeTxt.visible = updateTime = showTime;
		if(ClientPrefs.data.downScroll) timeTxt.y = FlxG.height - 44;
		if(ClientPrefs.data.timeBarType == 'Song Name') timeTxt.text = SONG.song;

		timeBar = new Bar(0, timeTxt.y + (timeTxt.height / 4), 'timeBar', function() return songPercent, 0, 1);
		timeBar.scrollFactor.set();
		timeBar.screenCenter(X);
		timeBar.alpha = 0;
		timeBar.visible = showTime;
		uiGroup.add(timeBar);
		uiGroup.add(timeTxt);

		noteGroup.add(strumLineNotes);

		if(ClientPrefs.data.timeBarType == 'Song Name')
		{
			timeTxt.size = 24;
			timeTxt.y += 3;
		}

		if (shaderEnabled) {
			// Rainbow Eyesore Effect
			masterPulse = new PulseEffect();
			masterPulse.waveAmplitude = 1;
			masterPulse.waveFrequency = 2;
			masterPulse.waveSpeed = 1;
			masterPulse.shader.uTime.value[0] = new flixel.math.FlxRandom().float(-100000, 100000);
			masterPulse.shader.uampmul.value[0] = 0;
		}

		generateSong();

		noteGroup.add(grpNoteSplashes);

		camFollow = new FlxObject();
		camFollow.setPosition(camPos.x, camPos.y);
		camPos.put();

		if (prevCamFollow != null)
		{
			camFollow = prevCamFollow;
			prevCamFollow = null;
		}
		add(camFollow);

		FlxG.camera.follow(camFollow, LOCKON, 0);
		FlxG.camera.zoom = defaultCamZoom;
		FlxG.camera.snapToTarget();

		FlxG.worldBounds.set(0, 0, FlxG.width, FlxG.height);
		moveCameraSection();

		healthBar = new Bar(0, FlxG.height * (!ClientPrefs.data.downScroll ? 0.89 : 0.11), 'healthBar', function() return health, 0, maxHealth);
		healthBar.screenCenter(X);
		healthBar.leftToRight = !reversedSide;
		healthBar.scrollFactor.set();
		healthBar.visible = !ClientPrefs.data.hideHud;
		healthBar.alpha = ClientPrefs.data.healthBarAlpha;
		reloadHealthBarColors();
		uiGroup.add(healthBar);

		iconP1 = new HealthIcon(reversedSide ? dad.healthIcon : boyfriend.healthIcon, true);
		iconP1.y = healthBar.y - 75;
		iconP1.visible = !ClientPrefs.data.hideHud;
		iconP1.alpha = ClientPrefs.data.healthBarAlpha;
		uiGroup.add(iconP1);

		iconP2 = new HealthIcon(reversedSide ? boyfriend.healthIcon : dad.healthIcon, false);
		iconP2.y = healthBar.y - 75;
		iconP2.visible = !ClientPrefs.data.hideHud;
		iconP2.alpha = ClientPrefs.data.healthBarAlpha;
		uiGroup.add(iconP2);

		scoreTxt = new FlxText(0, healthBar.y + 40, FlxG.width, "", 20);
		scoreTxt.setFormat(Paths.font("vcr.ttf"), 20, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		scoreTxt.scrollFactor.set();
		scoreTxt.borderSize = 1.25;
		scoreTxt.visible = !ClientPrefs.data.hideHud;
		uiGroup.add(scoreTxt);

		var botplayTxtY:Float = timeBar.y + (ClientPrefs.data.downScroll ? -80 : 55);
		switch (ClientPrefs.data.botplayPlace) {
			case "Health Bar":
				botplayTxtY = healthBar.y + (ClientPrefs.data.downScroll ? -80 : 70);
			case "Time Bar": // Omitted because nothing has changed.
		}

		botplayTxt = new FlxText(400, botplayTxtY, FlxG.width - 800, Language.getPhrase("Botplay").toUpperCase(), 32);
		botplayTxt.setFormat(Paths.font("vcr.ttf"), 32, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		botplayTxt.scrollFactor.set();
		botplayTxt.borderSize = 1.25;
		botplayTxt.visible = cpuControlled;
		uiGroup.add(botplayTxt);

		uiGroup.cameras = [camHUD];
		noteGroup.cameras = [camHUD];
		comboGroup.cameras = [camHUD];

		startingSong = true;

		health = maxHealth / 2;
		if (maxHealth < 2) maxHealth = 2;
		if (health > maxHealth) health = maxHealth;

		if (hitHealth < 0.0001) hitHealth = 0.0001;
		else if (hitHealth > 1) hitHealth = 1;

		if (missHealth < 0.0001) missHealth = 0.0001;
		else if (missHealth > 1) missHealth = 1;

		#if LUA_ALLOWED
		for (notetype in noteTypes)
			startLuasNamed('custom_notetypes/' + notetype + '.lua');
		for (event in eventsPushed)
			startLuasNamed('custom_events/' + event + '.lua');
		#end

		#if HSCRIPT_ALLOWED
		for (notetype in noteTypes)
			startHScriptsNamed('custom_notetypes/' + notetype + '.hx');
		for (event in eventsPushed)
			startHScriptsNamed('custom_events/' + event + '.hx');
		#end

		#if ZS_ALLOWED
		if (zsScript) {
			for (event in eventsPushed) {
				startZSScriptsNamed('custom_events/' + event + '.zs');
			}
		}
		#end

		noteTypes = null;
		eventsPushed = null;

		// SONG SPECIFIC SCRIPTS
		#if (LUA_ALLOWED || HSCRIPT_ALLOWED || ZS_ALLOWED)
		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'data/$songName/'))
			for (file in FileSystem.readDirectory(folder))
			{
				#if LUA_ALLOWED
				if (file.toLowerCase().endsWith('.lua')) {
					if (luaDebugger) {
						var luaScript = new FunkinLua(folder + file);
						LuaDebugger.enableDebugMode(luaScript);
					}
					else new FunkinLua(folder + file);
				}
				#end
				#if HSCRIPT_ALLOWED
				if (file.toLowerCase().endsWith('.hx')) {
					if (haxeDebugger) {
						var hscript = initHScript(folder + file);
						HaxeDebugger.enableTraceCapture(hscript, folder + file);
					}
					else initHScript(folder + file);
				}
				#end
				#if ZS_ALLOWED
				if (file.toLowerCase().endsWith('.zs') && zsScript)
					loadZSScript(folder + file);
				#end
			}
		#end

		if(eventNotes.length > 0)
		{
			for (event in eventNotes) event.strumTime -= eventEarlyTrigger(event);
			eventNotes.sort(sortByTime);
		}

		startCallback();
		RecalculateRating(false, false);

		FlxG.stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyPress);
		FlxG.stage.addEventListener(KeyboardEvent.KEY_UP, onKeyRelease);

		//PRECACHING THINGS THAT GET USED FREQUENTLY TO AVOID LAGSPIKES
		if(ClientPrefs.data.hitsoundVolume > 0) Paths.sound('hitsound');
		if(!ClientPrefs.data.ghostTapping) for (i in 1...4) Paths.sound('missnote$i');
		Paths.image('alphabet');

		if (PauseSubState.songName != null)
			Paths.music(PauseSubState.songName);
		else if(Paths.formatToSongPath(ClientPrefs.data.pauseMusic) != 'none')
			Paths.music(Paths.formatToSongPath(ClientPrefs.data.pauseMusic));

		resetRPC();

		stagesFunc(function(stage:BaseStage) stage.createPost());
		callOnScripts('onCreatePost');

		var splash:NoteSplash = new NoteSplash();
		grpNoteSplashes.add(splash);
		splash.alpha = 0.000001; //cant make it invisible or it won't allow precaching

		super.create();
		Paths.clearUnusedMemory();

		cacheCountdown();
		cachePopUpScore();

		if(eventNotes.length < 1) checkEventNote();
	}

	function set_songSpeed(value:Float):Float
	{
		if(generatedMusic)
		{
			var ratio:Float = value / songSpeed; //funny word huh
			if(ratio != 1)
			{
				for (note in notes.members) note.resizeByRatio(ratio);
				for (note in unspawnNotes) note.resizeByRatio(ratio);
			}
		}
		songSpeed = value;
		noteKillOffset = Math.max(Conductor.stepCrochet, 350 / songSpeed);
		return value;
	}

	function set_playbackRate(value:Float):Float
	{
		#if FLX_PITCH
		if(generatedMusic)
		{
			vocals.pitch = value;
			opponentVocals.pitch = value;
			FlxG.sound.music.pitch = value;

			for (note in notes.members) note.resizeByRatio(value);
			for (note in unspawnNotes) note.resizeByRatio(value);
		}
		playbackRate = value;
		FlxG.animationTimeScale = value;
		Conductor.offset = Reflect.hasField(SONG, 'offset') ? (SONG.offset / value) : 0;
		Conductor.safeZoneOffset = (ClientPrefs.data.safeFrames / 60) * 1000 * value;
		#if VIDEOS_ALLOWED
		if(videoCutscene != null && videoCutscene.videoSprite != null) videoCutscene.videoSprite.bitmap.rate = value;
		#end
		setOnScripts('playbackRate', playbackRate);
		#else
		playbackRate = 1.0; // ensuring -Crow
		#end
		return playbackRate;
	}

	#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
	public function addTextToDebug(text:String, color:FlxColor) {
		var newText:psychlua.DebugLuaText = luaDebugGroup.recycle(psychlua.DebugLuaText);
		newText.text = text;
		newText.color = color;
		newText.disableTime = 6;
		newText.alpha = 1;
		newText.setPosition(10, 8 - newText.height);

		luaDebugGroup.forEachAlive(function(spr:psychlua.DebugLuaText) {
			spr.y += newText.height + 2;
		});
		luaDebugGroup.add(newText);

		Sys.println(text);
	}
	#end

	public function reloadHealthBarColors() {
		if (reversedSide) {
			healthBar.setColors(FlxColor.fromRGB(boyfriend.healthColorArray[0], boyfriend.healthColorArray[1], boyfriend.healthColorArray[2]),
				FlxColor.fromRGB(dad.healthColorArray[0], dad.healthColorArray[1], dad.healthColorArray[2]));
		} else {
			healthBar.setColors(FlxColor.fromRGB(dad.healthColorArray[0], dad.healthColorArray[1], dad.healthColorArray[2]),
				FlxColor.fromRGB(boyfriend.healthColorArray[0], boyfriend.healthColorArray[1], boyfriend.healthColorArray[2]));
		}
	}

	public function addCharacterToList(newCharacter:String, type:Int) {
		switch(type) {
			case 0:
				if(!boyfriendMap.exists(newCharacter)) {
					var newBoyfriend:Character = new Character(0, 0, newCharacter, true);
					boyfriendMap.set(newCharacter, newBoyfriend);
					boyfriendGroup.add(newBoyfriend);
					startCharacterPos(newBoyfriend);
					newBoyfriend.alpha = 0.00001;
					startCharacterScripts(newBoyfriend.curCharacter);
				}

			case 1:
				if(!dadMap.exists(newCharacter)) {
					var newDad:Character = new Character(0, 0, newCharacter);
					dadMap.set(newCharacter, newDad);
					dadGroup.add(newDad);
					startCharacterPos(newDad, true);
					newDad.alpha = 0.00001;
					startCharacterScripts(newDad.curCharacter);
				}

			case 2:
				if(gf != null && !gfMap.exists(newCharacter)) {
					var newGf:Character = new Character(0, 0, newCharacter);
					newGf.scrollFactor.set(0.95, 0.95);
					gfMap.set(newCharacter, newGf);
					gfGroup.add(newGf);
					startCharacterPos(newGf);
					newGf.alpha = 0.00001;
					startCharacterScripts(newGf.curCharacter);
				}
		}
	}

	function startCharacterScripts(name:String)
	{
		if (haxeDebugger)
			HaxeDebugger.log('Loading character haxe scripts for: $name', "INFO");
		if (luaDebugger)
			LuaDebugger.log('Loading character lua scripts for: $name', "INFO");

		// Lua
		#if LUA_ALLOWED
		var doPush:Bool = false;
		var luaFile:String = 'characters/$name.lua';
		#if MODS_ALLOWED
		var replacePath:String = Paths.modFolders(luaFile);
		if(FileSystem.exists(replacePath))
		{
			luaFile = replacePath;
			doPush = true;
		}
		else
		{
			luaFile = Paths.getSharedPath(luaFile);
			if(FileSystem.exists(luaFile))
				doPush = true;
		}
		#else
		luaFile = Paths.getSharedPath(luaFile);
		if(Assets.exists(luaFile)) doPush = true;
		#end

		if(doPush)
		{
			for (script in luaArray)
			{
				if(script.scriptName == luaFile)
				{
					doPush = false;
					break;
				}
			}
			if(doPush) {
				if (luaDebugger) {
					LuaDebugger.logLua(luaFile, 'Loading character script', "INFO");
					var luaScript = new FunkinLua(luaFile);
					LuaDebugger.enableDebugMode(luaScript);
				}
				else new FunkinLua(luaFile);
			}
		}
		#end

		// HScript
		#if HSCRIPT_ALLOWED
		var doPush:Bool = false;
		var scriptFile:String = 'characters/' + name + '.hx';
		#if MODS_ALLOWED
		var replacePath:String = Paths.modFolders(scriptFile);
		if(FileSystem.exists(replacePath))
		{
			scriptFile = replacePath;
			doPush = true;
		}
		else
		#end
		{
			scriptFile = Paths.getSharedPath(scriptFile);
			if(FileSystem.exists(scriptFile))
				doPush = true;
		}

		if(doPush)
		{
			if(Iris.instances.exists(scriptFile))
				doPush = false;

			if(doPush) {
				if (haxeDebugger) {
					HaxeDebugger.logScript(scriptFile, 'Loading character script', "INFO");
					var hscript = initHScript(scriptFile);
					HaxeDebugger.enableTraceCapture(hscript, scriptFile);
				}
				else initHScript(scriptFile);
			}
		}
		#end
	}

	public function getLuaObject(tag:String):Dynamic
		return variables.get(tag);

	#if !flash
	function rebuildCameraShaderStack(cam:FlxCamera, stack:Array<CameraStackShader>):Void
	{
		var newCamEffects:Array<BitmapFilter> = [];
		for (e in stack)
			newCamEffects.push(new ShaderFilter(e.shader));
		cam.filters = newCamEffects;
	}

	function cleanCameraShaderStack(cam:FlxCamera, stack:Array<CameraStackShader>):Void
	{
		var newCamEffects:Array<BitmapFilter> = [];
		cam.filters = newCamEffects;
	}

	/**
	 * Stack post-process shaders on a camera (camGame, camHUD, camOther) or set `.shader` on a sprite / Lua object tag.
	 */
	public function addShaderToCamera(cam:String, effect:CameraStackShader):Void
	{
		if (!ClientPrefs.data.shaders)
			return;

		switch (cam.toLowerCase())
		{
			case 'camhud' | 'hud':
				camHUDShaders.push(effect);
				rebuildCameraShaderStack(camHUD, camHUDShaders);
			case 'camother' | 'other':
				camOtherShaders.push(effect);
				rebuildCameraShaderStack(camOther, camOtherShaders);
			case 'camgame' | 'game':
				camGameShaders.push(effect);
				rebuildCameraShaderStack(camGame, camGameShaders);
			default:
				if (variables.exists(cam))
				{
					var obj:Dynamic = variables.get(cam);
					if (obj != null)
						Reflect.setProperty(obj, 'shader', effect.shader);
				}
				else
				{
					try
					{
						var obj:Dynamic = Reflect.getProperty(this, cam);
						if (obj != null)
							Reflect.setProperty(obj, 'shader', effect.shader);
					}
					catch (_:Dynamic) {}
				}
		}
	}

	public function removeShaderFromCamera(cam:String, effect:CameraStackShader):Void
	{
		if (!ClientPrefs.data.shaders)
			return;

		switch (cam.toLowerCase())
		{
			case 'camhud' | 'hud':
				camHUDShaders.remove(effect);
				rebuildCameraShaderStack(camHUD, camHUDShaders);
			case 'camother' | 'other':
				camOtherShaders.remove(effect);
				rebuildCameraShaderStack(camOther, camOtherShaders);
			case 'camgame' | 'game':
				camGameShaders.remove(effect);
				rebuildCameraShaderStack(camGame, camGameShaders);
			default:
				if (variables.exists(cam))
				{
					var obj:Dynamic = variables.get(cam);
					if (obj != null)
						Reflect.setProperty(obj, 'shader', null);
				}
				else
				{
					try
					{
						var obj:Dynamic = Reflect.getProperty(this, cam);
						if (obj != null)
							Reflect.setProperty(obj, 'shader', null);
					}
					catch (_:Dynamic) {}
				}
		}
	}

	public function clearShaderFromCamera(cam:String, effect:CameraStackShader):Void
	{
		if (!ClientPrefs.data.shaders)
			return;

		switch (cam.toLowerCase())
		{
			case 'camhud' | 'hud':
				camHUDShaders = [];
				cleanCameraShaderStack(camHUD, camHUDShaders);
			case 'camother' | 'other':
				camOtherShaders = [];
				cleanCameraShaderStack(camOther, camOtherShaders);
			case 'camgame' | 'game':
				camGameShaders = [];
				cleanCameraShaderStack(camGame, camGameShaders);
			default:
				camGameShaders = [];
				cleanCameraShaderStack(camGame, camGameShaders);
		}
	}
	#end

	function startCharacterPos(char:Character, ?gfCheck:Bool = false) {
		if(gfCheck && char.curCharacter.startsWith('gf')) { //IF DAD IS GIRLFRIEND, HE GOES TO HER POSITION
			char.setPosition(GF_X, GF_Y);
			char.scrollFactor.set(0.95, 0.95);
			char.danceEveryNumBeats = 2;
		}
		char.x += char.positionArray[0];
		char.y += char.positionArray[1];
	}

	public var videoCutscene:VideoSprite = null;
	public function startVideo(name:String, forMidSong:Bool = false, canSkip:Bool = true, loop:Bool = false, playOnLoad:Bool = true)
	{
		#if VIDEOS_ALLOWED
		inCutscene = !forMidSong;
		canPause = forMidSong;

		var foundFile:Bool = false;
		var fileName:String = Paths.video(name);

		#if sys
		if (FileSystem.exists(fileName))
		#else
		if (OpenFlAssets.exists(fileName))
		#end
		foundFile = true;

		if (foundFile)
		{
			videoCutscene = new VideoSprite(fileName, forMidSong, canSkip, loop);
			if(forMidSong) videoCutscene.videoSprite.bitmap.rate = playbackRate;

			// Finish callback
			if (!forMidSong)
			{
				function onVideoEnd()
				{
					if (!isDead && generatedMusic && SONG.notes[Std.int(curStep / 16)] != null && !endingSong && !isCameraOnForcedPos)
					{
						moveCameraSection();
						FlxG.camera.snapToTarget();
					}
					videoCutscene = null;
					canPause = true;
					inCutscene = false;
					startAndEnd();
				}
				videoCutscene.finishCallback = onVideoEnd;
				videoCutscene.onSkip = onVideoEnd;
			}
			if (GameOverSubstate.instance != null && isDead) GameOverSubstate.instance.add(videoCutscene);
			else add(videoCutscene);

			if (playOnLoad)
				videoCutscene.play();
			return videoCutscene;
		}
		#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
		else addTextToDebug("Video not found: " + fileName, FlxColor.RED);
		#else
		else FlxG.log.error("Video not found: " + fileName);
		#end
		#else
		FlxG.log.warn('Platform not supported!');
		startAndEnd();
		#end
		return null;
	}

	function startAndEnd()
	{
		if(endingSong)
			endSong();
		else
			startCountdown();
	}

	var dialogueCount:Int = 0;
	public var psychDialogue:DialogueBoxPsych;
	//You don't have to add a song, just saying. You can just do "startDialogue(DialogueBoxPsych.parseDialogue(Paths.json(songName + '/dialogue')))" and it should load dialogue.json
	public function startDialogue(dialogueFile:DialogueFile, ?song:String = null):Void
	{
		// TO DO: Make this more flexible, maybe?
		if(psychDialogue != null) return;

		if(dialogueFile.dialogue.length > 0) {
			inCutscene = true;
			psychDialogue = new DialogueBoxPsych(dialogueFile, song);
			psychDialogue.scrollFactor.set();
			if(endingSong) {
				psychDialogue.finishThing = function() {
					psychDialogue = null;
					endSong();
				}
			} else {
				psychDialogue.finishThing = function() {
					psychDialogue = null;
					startCountdown();
				}
			}
			psychDialogue.nextDialogueThing = startNextDialogue;
			psychDialogue.skipDialogueThing = skipDialogue;
			psychDialogue.cameras = [camHUD];
			add(psychDialogue);
		} else {
			FlxG.log.warn('Your dialogue file is badly formatted!');
			startAndEnd();
		}
	}

	var startTimer:FlxTimer;
	var finishTimer:FlxTimer = null;

	// For being able to mess with the sprites on Lua
	public var countdownReady:FlxSprite;
	public var countdownSet:FlxSprite;
	public var countdownGo:FlxSprite;
	public static var startOnTime:Float = 0;

	function cacheCountdown()
	{
		var introAssets:Map<String, Array<String>> = new Map<String, Array<String>>();
		var introImagesArray:Array<String> = switch(stageUI) {
			case "pixel": ['pixelUI/ready-pixel', 'pixelUI/set-pixel', 'pixelUI/date-pixel'];
			case "normal": ["ready", "set" ,"go"];
			default: ['${uiPrefix}UI/ready${uiPostfix}', '${uiPrefix}UI/set${uiPostfix}', '${uiPrefix}UI/go${uiPostfix}'];
		}
		introAssets.set(stageUI, introImagesArray);
		var introAlts:Array<String> = introAssets.get(stageUI);
		for (asset in introAlts) Paths.image(asset);

		Paths.sound('intro3' + introSoundsSuffix);
		Paths.sound('intro2' + introSoundsSuffix);
		Paths.sound('intro1' + introSoundsSuffix);
		Paths.sound('introGo' + introSoundsSuffix);
	}

	public function startCountdown()
	{
		if(startedCountdown) {
			callOnScripts('onStartCountdown');
			return false;
		}

		seenCutscene = true;
		inCutscene = false;
		var ret:Dynamic = callOnScripts('onStartCountdown', null, true);
		if(ret != LuaUtils.Function_Stop) {
			if (skipCountdown || startOnTime > 0) skipArrowStartTween = true;

			canPause = true;
			generateStaticArrows(0);
			generateStaticArrows(1);
			for (i in 0...playerStrums.length) {
				setOnScripts('defaultPlayerStrumX' + i, playerStrums.members[i].x);
				setOnScripts('defaultPlayerStrumY' + i, playerStrums.members[i].y);
			}
			for (i in 0...opponentStrums.length) {
				setOnScripts('defaultOpponentStrumX' + i, opponentStrums.members[i].x);
				setOnScripts('defaultOpponentStrumY' + i, opponentStrums.members[i].y);
				//if(ClientPrefs.data.middleScroll) opponentStrums.members[i].visible = false;
			}

			startedCountdown = true;
			Conductor.songPosition = -Conductor.crochet * 5 + Conductor.offset;
			setOnScripts('startedCountdown', true);
			callOnScripts('onCountdownStarted');

			var swagCounter:Int = 0;
			if (startOnTime > 0) {
				clearNotesBefore(startOnTime);
				setSongTime(startOnTime - 350);
				return true;
			}
			else if (skipCountdown)
			{
				setSongTime(0);
				return true;
			}
			moveCameraSection();

			startTimer = new FlxTimer().start(Conductor.crochet / 1000 / playbackRate, function(tmr:FlxTimer)
			{
				characterBopper(tmr.loopsLeft);

				var introAssets:Map<String, Array<String>> = new Map<String, Array<String>>();
				var introImagesArray:Array<String> = switch(stageUI) {
					case "pixel": ['pixelUI/ready-pixel', 'pixelUI/set-pixel', 'pixelUI/date-pixel'];
					case "normal": ["ready", "set" ,"go"];
					default: ['${uiPrefix}UI/ready${uiPostfix}', '${uiPrefix}UI/set${uiPostfix}', '${uiPrefix}UI/go${uiPostfix}'];
				}
				introAssets.set(stageUI, introImagesArray);

				var introAlts:Array<String> = introAssets.get(stageUI);
				var antialias:Bool = (ClientPrefs.data.antialiasing && !isPixelStage);
				var tick:Countdown = THREE;

				switch (swagCounter)
				{
					case 0:
						FlxG.sound.play(Paths.sound('intro3' + introSoundsSuffix), 0.6);
						tick = THREE;
					case 1:
						countdownReady = createCountdownSprite(introAlts[0], antialias);
						FlxG.sound.play(Paths.sound('intro2' + introSoundsSuffix), 0.6);
						tick = TWO;
					case 2:
						countdownSet = createCountdownSprite(introAlts[1], antialias);
						FlxG.sound.play(Paths.sound('intro1' + introSoundsSuffix), 0.6);
						tick = ONE;
					case 3:
						countdownGo = createCountdownSprite(introAlts[2], antialias);
						FlxG.sound.play(Paths.sound('introGo' + introSoundsSuffix), 0.6);
						tick = GO;
					case 4:
						tick = START;
				}

				if(!skipArrowStartTween)
				{
					notes.forEachAlive(function(note:Note) {
						if(ClientPrefs.data.opponentStrums || note.mustPress)
						{
							note.copyAlpha = false;
							note.alpha = note.multAlpha;
							if(ClientPrefs.data.middleScroll && !note.mustPress)
								note.alpha *= 0.35;
						}
					});
				}

				stagesFunc(function(stage:BaseStage) stage.countdownTick(tick, swagCounter));
				callOnLuas('onCountdownTick', [swagCounter]);
				callOnHScript('onCountdownTick', [tick, swagCounter]);

				swagCounter += 1;
			}, 5);
		}
		return true;
	}

	inline private function createCountdownSprite(image:String, antialias:Bool):FlxSprite
	{
		var spr:FlxSprite = new FlxSprite().loadGraphic(Paths.image(image));
		spr.cameras = [camHUD];
		spr.scrollFactor.set();
		spr.updateHitbox();

		if (isPixelStage)
			spr.setGraphicSize(Std.int(spr.width * daPixelZoom));

		spr.screenCenter();
		spr.antialiasing = antialias;
		insert(members.indexOf(noteGroup), spr);
		FlxTween.tween(spr, {/*y: spr.y + 100,*/ alpha: 0}, Conductor.crochet / 1000, {
			ease: FlxEase.cubeInOut,
			onComplete: function(twn:FlxTween)
			{
				remove(spr);
				spr.destroy();
			}
		});
		return spr;
	}

	public function addBehindGF(obj:FlxBasic)
	{
		insert(members.indexOf(gfGroup), obj);
	}
	public function addBehindBF(obj:FlxBasic)
	{
		insert(members.indexOf(boyfriendGroup), obj);
	}
	public function addBehindDad(obj:FlxBasic)
	{
		insert(members.indexOf(dadGroup), obj);
	}

	public function clearNotesBefore(time:Float)
	{
		var i:Int = unspawnNotes.length - 1;
		while (i >= 0) {
			var daNote:Note = unspawnNotes[i];
			if(daNote.strumTime - 350 < time)
			{
				daNote.active = false;
				daNote.visible = false;
				daNote.ignoreNote = true;

				daNote.kill();
				unspawnNotes.remove(daNote);
				daNote.destroy();
			}
			--i;
		}

		i = notes.length - 1;
		while (i >= 0) {
			var daNote:Note = notes.members[i];
			if(daNote.strumTime - 350 < time)
			{
				daNote.active = false;
				daNote.visible = false;
				daNote.ignoreNote = true;
				invalidateNote(daNote);
			}
			--i;
		}
	}

	// fun fact: Dynamic Functions can be overriden by just doing this
	// `updateScore = function(miss:Bool = false) { ... }
	// its like if it was a variable but its just a function!
	// cool right? -Crow
	public dynamic function updateScore(miss:Bool = false, scoreBop:Bool = true)
	{
		var ret:Dynamic = callOnScripts('preUpdateScore', [miss], true);
		if (ret == LuaUtils.Function_Stop)
			return;

		updateScoreText();
		if (!miss && !cpuControlled && scoreBop)
			doScoreBop();

		callOnScripts('onUpdateScore', [miss]);
	}

	var playerNotesStr:String;
	var opponentNotesStr:String;
	var totalNotesStr:String;
	public dynamic function updateScoreText()
	{
		botSongScore = songScore;
		var str:String = Language.getPhrase('rating_$ratingName', ratingName);
		if(totalPlayed != 0)
		{
			var percent:Float = CoolUtil.floorDecimal(ratingPercent * 100, 2);
			str += ' (${percent}%) - ' + Language.getPhrase(ratingFC);
		}

		var numFormat = CoolUtil.floatToStringPrecision;
		var targetHealth:Float = health * 50;
		var hpShowStr:String;
		if (practiceMode) hpShowStr = FlxStringUtil.formatMoney(targetHealth, false) + ' %';
		else {
			if (healthBar.percent != 100) hpShowStr = numFormat(targetHealth, 4 - Std.string(Math.floor(targetHealth)).length, true) + (targetHealth >= 0.001 ? ' %' : '');
			else hpShowStr = Std.string(targetHealth) + ' %';
		}

		var tempScore:String;
		if (!cpuControlled) {
			if (!instakillOnMiss) {
				if (!practiceMode) {
					tempScore = Language.getPhrase('score_text', 'Score: {1} | Misses: {2} | Rating: {3} | HP: {4}', [songScore, songMisses, str, hpShowStr]);
				}
				else {
					tempScore = Language.getPhrase('score_text', 'Score: {1} | Misses: {2} | Practice Mode | HP: {3}', [songScore, songMisses, hpShowStr]);
				}
			}
			else {
				tempScore = Language.getPhrase('score_text_instakill', 'Score: {1} | Rating: {2} | Instant Kill Mode | HP: {3}', [songScore, str, hpShowStr]);
			}
		}
		else {
			playerNotesStr = Std.string(playerNotes);
			opponentNotesStr = Std.string(opponentNotes);
			totalNotesStr = Std.string(playerNotes + opponentNotes);
			tempScore = Language.getPhrase('bot_score_text', 'Score: {1} | Notes: {2} + {3} = {4} | HP: {5}', [botSongScore, opponentNotesStr, playerNotesStr, totalNotesStr, hpShowStr]);
		}
		scoreTxt.text = tempScore;
	}

	public dynamic function fullComboFunction()
	{
		var sicks:Int = ratingsData[0].hits;
		var goods:Int = ratingsData[1].hits;
		var bads:Int = ratingsData[2].hits;
		var shits:Int = ratingsData[3].hits;

		ratingFC = "";
		if(songMisses == 0)
		{
			if (bads > 0 || shits > 0) ratingFC = 'FC';
			else if (goods > 0) ratingFC = 'GFC';
			else if (sicks > 0) ratingFC = 'SFC';
		}
		else {
			if (songMisses < 10) ratingFC = 'SDCB';
			else ratingFC = 'Clear';
		}
	}

	public function doScoreBop():Void {
		if(!ClientPrefs.data.scoreZoom)
			return;

		if(scoreTxtTween != null)
			scoreTxtTween.cancel();

		scoreTxt.scale.x = 1.075;
		scoreTxt.scale.y = 1.075;
		scoreTxtTween = FlxTween.tween(scoreTxt.scale, {x: 1, y: 1}, 0.2, {
			onComplete: function(twn:FlxTween) {
				scoreTxtTween = null;
			}
		});
	}

	public function setSongTime(time:Float)
	{
		FlxG.sound.music.pause();
		vocals.pause();
		opponentVocals.pause();

		FlxG.sound.music.time = time - Conductor.offset;
		#if FLX_PITCH FlxG.sound.music.pitch = playbackRate; #end
		FlxG.sound.music.play();

		if (Conductor.songPosition < vocals.length)
		{
			vocals.time = time - Conductor.offset;
			#if FLX_PITCH vocals.pitch = playbackRate; #end
			vocals.play();
		}
		else vocals.pause();

		if (Conductor.songPosition < opponentVocals.length)
		{
			opponentVocals.time = time - Conductor.offset;
			#if FLX_PITCH opponentVocals.pitch = playbackRate; #end
			opponentVocals.play();
		}
		else opponentVocals.pause();
		Conductor.songPosition = time;
	}

	public function startNextDialogue() {
		dialogueCount++;
		callOnScripts('onNextDialogue', [dialogueCount]);
	}

	public function skipDialogue() {
		callOnScripts('onSkipDialogue', [dialogueCount]);
	}

	function startSong():Void
	{
		startingSong = false;
		FlxG.sound.list.add(inst);
		FlxG.sound.list.add(vocals);
		FlxG.sound.list.add(opponentVocals);

		@:privateAccess
		FlxG.sound.playMusic(inst._sound, 1, false);
		#if FLX_PITCH FlxG.sound.music.pitch = playbackRate; #end
		FlxG.sound.music.onComplete = finishSong.bind();
		vocals.play();
		opponentVocals.play();

		setSongTime(Math.max(0, startOnTime - 500) + Conductor.offset);
		startOnTime = 0;

		if(paused) {
			//trace('Oopsie doopsie! Paused sound');
			FlxG.sound.music.pause();
			vocals.pause();
			opponentVocals.pause();
		}

		stagesFunc(function(stage:BaseStage) stage.startSong());

		// Song duration in a float, useful for the time left feature
		songLength = FlxG.sound.music.length;
		FlxTween.tween(timeBar, {alpha: 1}, 0.5, {ease: FlxEase.circOut});
		FlxTween.tween(timeTxt, {alpha: 1}, 0.5, {ease: FlxEase.circOut});

		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence (with Time Left)
		if(autoUpdateRPC) DiscordClient.changePresence(detailsText, SONG.song + " (" + storyDifficultyText + ")", iconP2.getCharacter(), true, songLength);
		#end
		setOnScripts('songLength', songLength);
		callOnScripts('onSongStart');
	}

	private var noteTypes:Array<String> = [];
	private var eventsPushed:Array<String> = [];
	private var totalColumns: Int = 4;

	private function generateSong():Void
	{
		loadTime = Date.now().getTime();
		loadNoteTime = Date.now().getTime();
		syncTime = Date.now().getTime();

		#if sys
		if (ClientPrefs.data.disableGC) {
			MemoryUtil.enable();
			MemoryUtil.collect(true);
			MemoryUtil.disable();
		}
		#end

		songSpeed = SONG.speed;
		songSpeedType = ClientPrefs.getGameplaySetting('scrolltype');
		switch(songSpeedType)
		{
			case "multiplicative":
				songSpeed = SONG.speed * ClientPrefs.getGameplaySetting('scrollspeed');
			case "constant":
				songSpeed = ClientPrefs.getGameplaySetting('scrollspeed');
		}

		var songData = SONG;
		Conductor.bpm = songData.bpm;

		curSong = songData.song;

		try
		{
			if (songData.needsVoices)
			{
				var playerVocals = Paths.voices(songData.song, (boyfriend.vocalsFile == null || boyfriend.vocalsFile.length < 1) ? 'Player' : boyfriend.vocalsFile);
				vocals.loadEmbedded(playerVocals != null ? playerVocals : Paths.voices(songData.song));

				var oppVocals = Paths.voices(songData.song, (dad.vocalsFile == null || dad.vocalsFile.length < 1) ? 'Opponent' : dad.vocalsFile);
				if(oppVocals != null && oppVocals.length > 0) opponentVocals.loadEmbedded(oppVocals);
			}
		}
		catch (e:Dynamic) {}

		#if FLX_PITCH
		vocals.pitch = playbackRate;
		opponentVocals.pitch = playbackRate;
		#end

		try
		{
			inst.loadEmbedded(Paths.inst(songData.song));
		}
		catch (e:Dynamic) {}

		notes = new NoteGroup();
		skipNotes = new NoteGroup();
		noteGroup.add(notes);

		try
		{
			var eventsChart:SwagSong = Song.getChart('events', songName);
			if(eventsChart != null)
				for (event in eventsChart.events) //Event Notes
					for (i in 0...event[1].length)
						makeEvent(event, i);
		}
		catch(e:Dynamic) {}

		if (!loaded) {
			var oldNote:Note = null;
			var sectionsData:Array<SwagSection> = SONG.notes;
			var daBpm:Float = Conductor.bpm;

			var isDesktop:Bool = true;
			var loadNoteTime:Float = 0;
			var syncTime:Float = 0;
			var progressUpdateTime:Float = 0.05;
			var cnt:Int = 0;
			var parsedNotes:Int = 0;
			var loadTime:Float = 0;
			var shownProgress:Bool = false;
			var secCnt:Int = 0;
			var notes:Int = 0;
			var sectionNoteCnt:Int = 0;
			var sustainNoteCnt:Int = 0;
			var sustainTotalCnt:Int = 0;
			var strumTime:Float;
			var noteColumn:Int;
			var holdLength:Float;
			var noteType:String;
			var gottaHitNote:Bool;
			var swagNote:CastNote = { strumTime: 0, noteData: 0 };
			var roundSus:Int;
			var curStepCrochet:Float;
			var sustainNote:CastNote;
			var burst = null;
			var chartNoteData:Int = 0;
			var strumTimeVector:haxe.ds.Vector<Float> = new haxe.ds.Vector(8, 0.0);
			var updateElapse:Float = 0.01;
			var removeTime:Float = ClientPrefs.data.ghostRange; // ghost note range

			var totalNoteCnt:Int = 0;
			for (section in sectionsData) {
				totalNoteCnt += section.sectionNotes.length;
			}
			trace('[DEBUG] Total sections: ${sectionsData.length}, Total notes: $totalNoteCnt');

			unspawnNotes.resize(totalNoteCnt);

			function showProgress(force:Bool = false) {
				if (Main.isConsoleAvailable)
				{
					if ((Date.now().getTime() - syncTime > progressUpdateTime) || force)
					{
						Sys.stdout().writeString('\x1b[0GLoading $cnt/${SONG.notes.length} ($parsedNotes notes)');
						syncTime = Date.now().getTime();
					}
				} else if (isDesktop && force) {
					Sys.println('Loading $cnt/${SONG.notes.length} ($parsedNotes notes)');
				}
			}

			function extractSpamData(note:Array<Dynamic>):Array<Float> {
				for (slot in [3, 4]) {
					var field = note[slot];
					if (Std.isOfType(field, Array)) {
						return cast field;
					} else if (field != null && field.cmpSpam != null) {
						var bd = field.cmpSpam;
						if (Std.isOfType(bd, Array)) return bd;
					}
				}
				return null;
			}

			for (section in sectionsData)
			{
				sectionNoteCnt = 0;
				trace('[DEBUG] Processing section ${secCnt + 1}/${sectionsData.length}, notes: ${section.sectionNotes.length}');
				if (section.changeBPM != null && section.changeBPM && section.bpm != null && daBpm != section.bpm)
					daBpm = section.bpm;

				for (songNotes in section.sectionNotes)
				{
					strumTime = songNotes[0];
					chartNoteData = songNotes[1];
					noteColumn = Std.int(chartNoteData % totalColumns);
					gottaHitNote = (chartNoteData < totalColumns);

					if (skipGhostNotes && sectionNoteCnt != 0) {
						if (Math.abs(strumTimeVector[chartNoteData] - strumTime) <= removeTime) {
							ghostNotesCaught++;
							(ghostDensity) ? swagNote.density++ : swagNote.density = 1;
							continue;
						} else {
							strumTimeVector[chartNoteData] = strumTime;
						}
					}

					swagNote = {
						strumTime: songNotes[0],
						noteData: noteColumn
					};
					if (skipGhostNotes && (swagNote.density == null || swagNote.density > 1)) swagNote.density = 1;

					if (Std.isOfType(songNotes[3], String))
						swagNote.noteType = songNotes[3];

					burst = extractSpamData(songNotes);
					if (burst != null) swagNote.cmpSpam = burst;

					swagNote.noteData |= gottaHitNote ? 1 << 8 : 0; // mustHit
					swagNote.noteData |= (section.gfSection && gottaHitNote) || songNotes[3] == 'GF Sing' || songNotes[3] == 4 ? 1 << 11 : 0; // gfNote
					swagNote.noteData |= (section.altAnim || songNotes[3] == 'Alt Animation' || songNotes[3] == 1) ? 1 << 12 : 0; // altAnim
					swagNote.noteData |= (songNotes[3] == 'No Animation' || songNotes[3] == 5) ? 1 << 13 : 0; // noAnimation

					unspawnNotes[cnt] = swagNote;

					if (songNotes[2] > 0.0)
					{
						swagNote.holdLength = songNotes[2];

						curStepCrochet = 15000 / daBpm;
						roundSus = Math.round(swagNote.holdLength / curStepCrochet);
						if (roundSus > 0)
						{
							for (susNote in 0...roundSus)
							{
								sustainNote = {
									strumTime: swagNote.strumTime + curStepCrochet * susNote,
									noteData: swagNote.noteData,
									noteType: swagNote.noteType
								};
								if (!Math.isNaN(swagNote.density)) sustainNote.density = swagNote.density;

								sustainNote.noteData |= 1 << 9; // isHold
								sustainNote.noteData |= susNote == roundSus - 1 ? 1 << 10 : 0; // isHoldEnd

								unspawnSustainNotes.push(sustainNote);
								sustainNoteCnt++;
							}
							sustainTotalCnt += sustainNoteCnt;
						}
					}

					if (!noteTypes.contains(swagNote.noteType))
						noteTypes.push(swagNote.noteType);

					sectionNoteCnt++;
					cnt++;
				}
				notes += sectionNoteCnt;
				secCnt++;
				trace('[DEBUG] Section ${secCnt} done, sectionNoteCnt: $sectionNoteCnt, total notes so far: $notes');
			}

			showProgress(isDesktop);
			trace('[DEBUG] All sections processed. Total notes: $notes, unspawnNotes length: ${unspawnNotes.length}');

			if (skipGhostNotes) {
				if (ghostNotesCaught > 0) {
					Sys.println('Overlapped Notes Cleared: $ghostNotesCaught');
					unspawnNotes.resize(notes);
				}
				else {
					Sys.println('WOW! There are no overlapped notes. Great charting!');
				}
			}

			Sys.println('Merging Notes...');
			for (usn in unspawnSustainNotes)
				unspawnNotes.push(usn);

			unspawnSustainNotes.resize(0);

			Sys.println('Sorting Notes...');
			unspawnNotes.sort(function(a, b) {
				return Reflect.compare(a.strumTime, b.strumTime);
			});

			Sys.println('\n[ --- "${SONG.song.toUpperCase()}" CHART INFO --- ]');

			var takenTime = CoolUtil.floorDecimal((Date.now().getTime() - loadTime) / 1000, 6);
			var takenNoteTime = CoolUtil.floorDecimal((Date.now().getTime() - loadNoteTime) / 1000, 6);

			Sys.println('Loaded $parsedNotes notes!\n' +
'Sustain notes amount: $sustainTotalCnt' + '\n' +
'Taken time: $takenTime sec\n' +
'Average NPS in loading: ${Math.round(parsedNotes / takenNoteTime)}');

			if (skipGhostNotes) {
				if (ghostNotesCaught > 0) {
					Sys.println('Overlapped Notes Cleared: $ghostNotesCaught');
					unspawnNotes.resize(notes);
				}
				else {
					Sys.println('WOW! There are no overlapped notes. Great charting!');
				}
			}
		}

		trace('["${SONG.song.toUpperCase()}" CHART INFO]: Notes Loaded: $parsedNotes');
		for (event in songData.events) //Event Notes
			for (i in 0...event[1].length)
				makeEvent(event, i);

		unspawnNotes.sort(sortByTime);

		trace('[FAST NOTE PARSING] Generated ${unspawnNotes.length} Notes for song "${SONG.song}"');
		trace('Loading ${SONG.song} (${unspawnNotes.length} notes)');

		#if sys
		if (ClientPrefs.data.disableGC) {
			MemoryUtil.enable();
			MemoryUtil.collect(true);
			MemoryUtil.disable();
		}
		#end

		generatedMusic = loaded = true;
	}

	// called only once per different event (Used for precaching)
	function eventPushed(event:EventNote) {
		eventPushedUnique(event);
		if(eventsPushed.contains(event.event)) {
			return;
		}

		stagesFunc(function(stage:BaseStage) stage.eventPushed(event));
		eventsPushed.push(event.event);
	}

	// called by every event with the same name
	function eventPushedUnique(event:EventNote) {
		switch(event.event) {
			case "Change Character":
				var charType:Int = 0;
				switch(event.value1.toLowerCase()) {
					case 'gf' | 'girlfriend':
						charType = 2;
					case 'dad' | 'opponent':
						charType = 1;
					default:
						var val1:Int = Std.parseInt(event.value1);
						if(Math.isNaN(val1)) val1 = 0;
						charType = val1;
				}

				var newCharacter:String = event.value2;
				addCharacterToList(newCharacter, charType);

			case 'Play Sound':
				Paths.sound(event.value1); //Precache sound
		}
		stagesFunc(function(stage:BaseStage) stage.eventPushedUnique(event));
	}

	function eventEarlyTrigger(event:EventNote):Float {
		var returnedValue:Null<Float> = callOnScripts('eventEarlyTrigger', [event.event, event.value1, event.value2, event.strumTime], true);
		if(returnedValue != null && returnedValue != 0) {
			return returnedValue;
		}

		switch(event.event) {
			case 'Kill Henchmen': //Better timing so that the kill sound matches the beat intended
				return 280; //Plays 280ms before the actual position
		}
		return 0;
	}

	public static function sortByTime(Obj1:Dynamic, Obj2:Dynamic):Int
		return FlxSort.byValues(FlxSort.ASCENDING, Obj1.strumTime, Obj2.strumTime);

	function makeEvent(event:Array<Dynamic>, i:Int)
	{
		var subEvent:EventNote = {
			strumTime: event[0] + ClientPrefs.data.noteOffset,
			event: event[1][i][0],
			value1: event[1][i][1],
			value2: event[1][i][2]
		};
		eventNotes.push(subEvent);
		eventPushed(subEvent);
		callOnScripts('onEventPushed', [subEvent.event, subEvent.value1 != null ? subEvent.value1 : '', subEvent.value2 != null ? subEvent.value2 : '', subEvent.strumTime]);
	}

	public var skipArrowStartTween:Bool = false; //for lua
	private function generateStaticArrows(player:Int):Void
	{
		var strumLineX:Float = ClientPrefs.data.middleScroll ? STRUM_X_MIDDLESCROLL : STRUM_X;
		var strumLineY:Float = ClientPrefs.data.downScroll ? (FlxG.height - 150) : 50;
		for (i in 0...4)
		{
			// FlxG.log.add(i);
			var targetAlpha:Float = 1;
			if (player < 1)
			{
				if(!ClientPrefs.data.opponentStrums) targetAlpha = 0;
				else if(ClientPrefs.data.middleScroll) targetAlpha = 0.35;
			}

			var babyArrow:StrumNote = new StrumNote(strumLineX, strumLineY, i, player);
			babyArrow.downScroll = ClientPrefs.data.downScroll;
			if (!isStoryMode && !skipArrowStartTween)
			{
				//babyArrow.y -= 10;
				babyArrow.alpha = 0;
				FlxTween.tween(babyArrow, {/*y: babyArrow.y + 10,*/ alpha: targetAlpha}, 1, {ease: FlxEase.circOut, startDelay: 0.5 + (0.2 * i)});
			}
			else babyArrow.alpha = targetAlpha;

			// Swap player/opponent assignments if reversedSide is enabled
			var actualPlayer:Int = reversedSide ? (player == 1 ? 0 : 1) : player;

			if (actualPlayer == 1)
				playerStrums.add(babyArrow);
			else
			{
				if(ClientPrefs.data.middleScroll)
				{
					babyArrow.x += 310;
					if(i > 1) { //Up and Right
						babyArrow.x += FlxG.width / 2 + 25;
					}
				}
				opponentStrums.add(babyArrow);
			}

			strumLineNotes.add(babyArrow);
			babyArrow.playerPosition();
		}
	}

	override function openSubState(SubState:FlxSubState)
	{
		stagesFunc(function(stage:BaseStage) stage.openSubState(SubState));
		if (paused)
		{
			if (FlxG.sound.music != null)
			{
				FlxG.sound.music.pause();
				vocals.pause();
				opponentVocals.pause();
			}
			FlxTimer.globalManager.forEach(function(tmr:FlxTimer) if(!tmr.finished) tmr.active = false);
			FlxTween.globalManager.forEach(function(twn:FlxTween) if(!twn.finished) twn.active = false);
		}

		super.openSubState(SubState);
	}

	public var canResync:Bool = true;
	override function closeSubState()
	{
		super.closeSubState();

		stagesFunc(function(stage:BaseStage) stage.closeSubState());
		if (paused)
		{
			if (FlxG.sound.music != null && !startingSong && canResync)
			{
				resyncVocals();
			}
			FlxTimer.globalManager.forEach(function(tmr:FlxTimer) if(!tmr.finished) tmr.active = true);
			FlxTween.globalManager.forEach(function(twn:FlxTween) if(!twn.finished) twn.active = true);

			paused = false;
			callOnScripts('onResume');
			resetRPC(startTimer != null && startTimer.finished);
		}
	}

	#if DISCORD_ALLOWED
	override public function onFocus():Void
	{
		super.onFocus();
		if (!paused && health > 0)
		{
			resetRPC(Conductor.songPosition > 0.0);
		}
	}

	override public function onFocusLost():Void
	{
		super.onFocusLost();
		if (!paused && health > 0 && autoUpdateRPC)
		{
			DiscordClient.changePresence(detailsPausedText, SONG.song + " (" + storyDifficultyText + ")", iconP2.getCharacter());
		}
	}
	#end

	// Updating Discord Rich Presence.
	public var autoUpdateRPC:Bool = true; //performance setting for custom RPC things
	function resetRPC(?showTime:Bool = false)
	{
		#if DISCORD_ALLOWED
		if(!autoUpdateRPC) return;

		if (showTime)
			DiscordClient.changePresence(detailsText, SONG.song + " (" + storyDifficultyText + ")", iconP2.getCharacter(), true, songLength - Conductor.songPosition - ClientPrefs.data.noteOffset);
		else
			DiscordClient.changePresence(detailsText, SONG.song + " (" + storyDifficultyText + ")", iconP2.getCharacter());
		#end
	}

	public var paused:Bool = false;
	public var canReset:Bool = true;
	var startedCountdown:Bool = false;
	var canPause:Bool = true;
	var freezeCamera:Bool = false;
	var allowDebugKeys:Bool = true;

	override public function update(elapsed:Float)
	{
		globalElapsed = FlxG.elapsed * playbackRate;

		for (i in 0...8) {
			splashMoment[i] = 0;
			animationMoment[i] = 0;
		}

		if(!inCutscene && !paused && !freezeCamera) {
			FlxG.camera.followLerp = 0.04 * cameraSpeed * playbackRate;
			var idleAnim:Bool = (boyfriend.getAnimationName().startsWith('idle') || boyfriend.getAnimationName().startsWith('danceLeft') || boyfriend.getAnimationName().startsWith('danceRight'));
			if(!startingSong && !endingSong && idleAnim) {
				boyfriendIdleTime += elapsed;
				if(boyfriendIdleTime >= 0.15) { // Kind of a mercy thing for making the achievement easier to get as it's apparently frustrating to some playerss
					boyfriendIdled = true;
				}
			} else {
				boyfriendIdleTime = 0;
			}
		}
		else FlxG.camera.followLerp = 0;
		callOnScripts('onUpdate', [elapsed]);

		super.update(elapsed);

		setOnScripts('curDecStep', curDecStep);
		setOnScripts('curDecBeat', curDecBeat);

		if(botplayTxt != null && botplayTxt.visible) {
			botplaySine += 180 * elapsed;
			botplayTxt.alpha = 1 - Math.sin((Math.PI * botplaySine) / 180);
		}

		if (controls.PAUSE && startedCountdown && canPause)
		{
			var ret:Dynamic = callOnScripts('onPause', null, true);
			if(ret != LuaUtils.Function_Stop) {
				openPauseMenu();
			}
		}

		if(!endingSong && !inCutscene && allowDebugKeys)
		{
			if (controls.justPressed('debug_1'))
				openChartEditor();
			else if (controls.justPressed('debug_2'))
				openCharacterEditor();
		}

		if (healthBar.bounds.max != null && health >= healthBar.bounds.max)
			health = healthBar.bounds.max;

		updateIconsScale(elapsed);
		updateIconsPosition();

		if (startedCountdown && !paused)
		{
			Conductor.songPosition += elapsed * 1000 * playbackRate;
			if (Conductor.songPosition >= Conductor.offset)
			{
				Conductor.songPosition = FlxMath.lerp(FlxG.sound.music.time + Conductor.offset, Conductor.songPosition, Math.exp(-elapsed * 5));
				var timeDiff:Float = Math.abs((FlxG.sound.music.time + Conductor.offset) - Conductor.songPosition);
				if (timeDiff > 1000 * playbackRate)
					Conductor.songPosition = Conductor.songPosition + 1000 * FlxMath.signOf(timeDiff);
			}
		}

		if (!startingSong && !endingSong && !paused && canResync)
			checkSync();

		if (startingSong)
		{
			if (startedCountdown && Conductor.songPosition >= Conductor.offset)
				startSong();
			else if(!startedCountdown)
				Conductor.songPosition = -Conductor.crochet * 5 + Conductor.offset;
		}
		else if (!paused && updateTime)
		{
			var curTime:Float = Math.max(0, Conductor.songPosition - ClientPrefs.data.noteOffset);
			songPercent = (curTime / songLength);

			var songCalc:Float = (songLength - curTime);
			if(ClientPrefs.data.timeBarType == 'Time Elapsed') songCalc = curTime;

			var secondsTotal:Int = Math.floor(songCalc / 1000);
			if(secondsTotal < 0) secondsTotal = 0;

			if(ClientPrefs.data.timeBarType != 'Song Name')
				timeTxt.text = FlxStringUtil.formatTime(secondsTotal, false);
		}

		if (camZooming)
		{
			FlxG.camera.zoom = FlxMath.lerp(defaultCamZoom, FlxG.camera.zoom, Math.exp(-elapsed * 3.125 * camZoomingDecay * playbackRate));
			camHUD.zoom = FlxMath.lerp(1, camHUD.zoom, Math.exp(-elapsed * 3.125 * camZoomingDecay * playbackRate));
		}

		FlxG.watch.addQuick("secShit", curSection);
		FlxG.watch.addQuick("beatShit", curBeat);
		FlxG.watch.addQuick("stepShit", curStep);

		hit = skipHit = 0;
		shownCnt = skipBf = skipOp = 0;

		// RESET = Quick Game Over Screen
		if (!ClientPrefs.data.noReset && controls.RESET && canReset && !inCutscene && startedCountdown && !endingSong)
		{
			health = 0;
			trace("RESET = True");
		}
		doDeathCheck();

		if (shaderEnabled) {
			for(wig in wiggleMap) {
				wig.update(globalElapsed);
			}

			if (shaderUpdates.length > 0)
				for (f in shaderUpdates)
					f(elapsed);

			if (allowDisableAt == curStep || isDead)
				allowDisable = true;

			if (allowDisable) {
				masterPulse.shader.uampmul.value[0] -= (globalElapsed / 2);
			}

			if (masterPulse.shader.uampmul.value[0] > 0) {
				masterPulse.update(globalElapsed);
			}
		}

		// NPS Zone
		if ((showInfoType == "Notes Per Second" || showInfoType == "NPS & Rendered") && !paused) {
			npsMod = bfNpsAdd > 0 || opNpsAdd > 0;
			bothNpsAdd = bfNpsAdd > 0 && opNpsAdd > 0;

			if (npsMod) {
				if (globalNoteHit) {
					if (opNpsAdd > 0) {
						doAnim(null, false);
						opSideHit -= bothNpsAdd ? opSideHit : Math.max(opSideHit, bfSideHit);
					}
					if (bfNpsAdd > 0) {
						doAnim(null, true);
						bfSideHit -= bothNpsAdd ? bfSideHit : Math.max(opSideHit, bfSideHit);
					}

					if (!npsHoldTimerWorked) {
						npsHoldTimer.start(FlxMath.bound(npsHoldTime, 0, 1), t -> bfNpsAdd = opNpsAdd = 0);
						npsHoldTimerWorked = true;
					}
				}
				opSideHit += opNpsAdd * globalElapsed;
				bfSideHit += bfNpsAdd * globalElapsed;
			}
			npsTime = Math.round(Conductor.songPosition);

			if (opSideHit > 0) opNps.set(npsTime, opSideHit);
			if (bfSideHit > 0) nps.set(npsTime, bfSideHit);

			for (key => value in opNps) {
				if (key + 1000 > npsTime) {
					if (opSideHit > 0) {
						opNpsVal += opSideHit;
						opSideHit = 0;
					} else continue;
				} else {
					opNpsVal -= value;
					opNps.remove(key);
				}
			}

			for (key => value in nps) {
				if (key + 1000 > npsTime) {
					if (bfSideHit > 0) {
						bfNpsVal += bfSideHit;
						bfSideHit = 0;
					} else continue;
				} else {
					bfNpsVal -= value;
					nps.remove(key);
				}
			}

			totalNpsVal = opNpsVal + bfNpsVal;

			totalNpsMax = Math.max(totalNpsVal, totalNpsMax);
			opNpsMax = Math.max(opNpsVal, opNpsMax);
			bfNpsMax = Math.max(bfNpsVal, bfNpsMax);
		}

		if (changeInfo) {
			if (FlxG.keys.justPressed.UP) --columnIndex;
			if (FlxG.keys.justPressed.DOWN) ++columnIndex;

			if (columnIndex >= columns) columnIndex = 0;
			if (columnIndex < 0) columnIndex = FlxMath.maxInt(0, columns-1);

			if (debugInfos) {
				popUpDebug.fill(0); popUpAlive = 0;
				// popUpGroup doesn't exist in ZS-Engine - popup debug disabled
			}
		}

		if (showInfoType != "None") {
			var info:String = '';
			switch (showInfoType) {
				case 'Notes Per Second', 'Rendered Notes', 'NPS & Rendered':
					var npsInfo:String = '', renderedInfo:String = '';
					var flag:Int = switch (showInfoType) {
						case 'NPS & Rendered': 3;
						case 'Rendered Notes': 2;
						case 'Notes Per Second': 1;
						case _: 0; // same as default
					}

					if (toBool(flag & 1)) {
						var nps:Array<Float> = [
							Math.fround(opNpsVal),
							Math.fround(bfNpsVal),
							Math.fround(totalNpsVal),
							Math.fround(opNpsMax),
							Math.fround(bfNpsMax),
							Math.fround(totalNpsMax),
						];

						var lengths:Array<Int> = [Std.string(nps[3]).length, Std.string(nps[4]).length, Std.string(nps[5]).length];
						var len:Null<Int> = CoolUtil.integerArrayUtil(lengths, 0);
						var npsStr:Array<String> = [for (n in nps) fillNum(n, len, ' '.code, numberDelimit)];

						npsInfo = '${npsStr[0]}/${npsStr[3]}\n'
							+ '${npsStr[1]}/${npsStr[4]}\n'
							+ '${npsStr[2]}/${npsStr[5]}';

						npsStr.resize(0); nps.resize(0); len = null;
					}

					if (toBool(flag & 2)) {
						skipMax = Math.max(skipCnt, skipMax);

						if (numberDelimit)
							renderedInfo = 'Rendered/Skipped: ${formatD(Math.max(notes.countLiving(), 0))}/${formatD(skipCnt)}/${formatD(notes.length)}/${formatD(skipMax)}';
						else
							renderedInfo = 'Rendered/Skipped: ${Math.max(notes.countLiving(), 0)}/$skipCnt/${notes.length}/$skipMax';
					}

					info = npsInfo + (npsInfo != '' && renderedInfo != '' ? '\n' : '') + renderedInfo;
				case 'Note Splash Counter':
					var buf:StringBuf = new StringBuf();
					buf.add("[");
					for (index => splash in splashUsing) {
						buf.add(splash.length.hex());
						if (index < splashUsing.length-1)
							buf.add(",");
					} buf.add("]\n[");
					for (i in 0...splashMoment.length) {
						buf.add(splashMoment[i].hex());
						if (i < splashMoment.length-1)
							buf.add(",");
					}
					if (enableHoldSplash) {
						buf.add("]\n[");
						for (i in 0...susplashMap.length) {
							buf.add(susplashMap[i].holding ? 1 : 0);
							if (i < susplashMap.length-1)
								buf.add(",");
						}
					}
					buf.add("]");
					info = buf.toString();
					buf = null;
				case 'Note Spawn Time':
					info = 'Speed: ${CoolUtil.decimal(songSpeed, 3)}'
						+ ' / Time: ${CoolUtil.decimal(shownTime, 1)} ms'
						+ ' / Capacity: ${numFormat(safeTime, 1)}'
						+ ' % / Skip: $skipTimeOut/$skipTotalCnt';
				#if desktop
				case 'Video Info':
					info = numFormat(elapsedNano * 1000, 1) + " ms / " + (numberDelimit ? formatD(frameCount) : Std.string(frameCount));
				#end
				case 'Note Info':
					info = hex2bin(noteDataInfo.hex(4));
					if (dunceNote != null) info += '\nX:${fillNum(dunceNote.x, 5, 32)}, W:${fillNum(dunceNote.width, 5, 32)}, Offset:${fillNum(dunceNote.offset.x, 5, 32)}';
				case 'Strums Info':
					var additional:Int = 0;
					for (strums in [opponentStrums, playerStrums]) {
						for (strum in strums) {
							switch(strum.animation.curAnim.name) {
								case "static": additional = 0;
								case "press": additional = 1;
								case "confirm": additional = 2;
							}
							info += ', $additional';
						}
					}
					info = info.substr(2);
				case 'Song Info':
					switch (columnIndex) {
						case 0:
							info = 'BPM: ${Conductor.bpm}, Sections: ${curSection+1}/${Math.max(curBeat+1,0)}/${Math.max(curStep+1,0)}, Update Cnt: ${updateMaxSteps}';
							info += '\ncurDecBeat: ${numFormat(curDecBeat, 6)}, bopRatio: ${numFormat(bopRatio, 6)}';
						default:
							var secBeat:Float = getBeatsOnSection();
							info = 'BPM: ${Conductor.bpm}, Sections: ${curSection+1}/${Math.max(curBeat % secBeat + 1,0)}/${Math.max(curStep % secBeat + 1,0)}, Update Cnt: ${updateMaxSteps}';
							info += '\ncurDecBeat: ${numFormat(curDecBeat, 6)}, bopRatio: ${numFormat(bopRatio, 6)}';
					}
				case 'Music Sync Info':
					info = 'Desync (range of -${thresholdTime}ms ~ ${thresholdTime}ms)\n\n'
						 + (bfVocal ? "\n" : "") + (opVocal ? "\n" : "")
						 + 'Sync Count: $desyncCount';
					for (index => bar in desyncMusicBar) {
						bar.value = desyncTimes[index];
						bar.updateBar();
					}
				case 'Debug Info':
					debugInfos = true;
					switch (columnIndex) {
						case 0:
							if (betterRecycle) {
								var f = notes.debugInfo();
								info = '${f[0]} / ${f[1]}, ${numFormat(f[2], 3)}';
								f = null;
							} else {
								info = 'Up/Down Key to change information';
							}
						case 1:
							info = '${numFormat(dad != null ? dad.holdTimer : Math.NaN, 3)}, '
								 + '${numFormat(gf != null ? gf.holdTimer : Math.NaN, 3)}, '
								 + '${numFormat(boyfriend != null ? boyfriend.holdTimer : Math.NaN, 3)}';
						case 2:
							info = 'No Popups';
						case 3:
							info = 'Processed Real Notes: $processedReal / ${numFormat(processedRealElapsed * 1000, 3)} ms';
						case 4:
							info = '${skipAnim[0]} / ${skipAnim[1]} / ${skipAnim[2]}\n${loopVector[0].strumTime} / ${loopVector[1].strumTime}';
						case 5:
							info = '${revStr(hex2bin(hit.hex(2)))}\n${revStr(hex2bin(skipHit.hex(2)))}';
						case 6:
							for (i in 0...8) {
								info += '${numFormat(iDist[i], 1)}, ';
							}
							info = info.substring(0, info.length - 2) + "\n";
							for (i in 0...8) {
								info += '${toInt(currSus[i])}, ';
							}
							info = info.substring(0, info.length - 2) + "\n";
							for (i in 0...8) {
								info += '${toInt(prevSus[i])}, ';
							}
							info = info.substring(0, info.length - 2);
					}
			}
			infoTxt.text = info;
			info = null;
		} else {
			if (infoTxt.text.length > 0) infoTxt.text = "";
		}

		// processFirst: run note update BEFORE spawn
		if (processFirst && generatedMusic)
		{
			if(!inCutscene)
			{
				if(!cpuControlled)
					keysCheck();
				else
					playerDance();

				if (notes.length > 0)
				{
					if (startedCountdown)
					{
						var fakeCrochet:Float = (60 / SONG.bpm) * 1000;
						var i:Int = notes.length - 1;
						var daNote:Note;

						while (i >= 0)
						{
							daNote = notes.members[i];
							if (daNote == null || !daNote.exists) continue;

							canBeHit = Conductor.songPosition - daNote.strumTime > 0;
							tooLate = Conductor.songPosition - daNote.strumTime > noteKillOffset;
							if (tooLate) {
								if (daNote.mustPress && !cpuControlled && !daNote.ignoreNote && !endingSong && (daNote.tooLate || !daNote.wasGoodHit))
									noteMiss(daNote);
								else if (!daNote.mustPress && !daNote.hitByOpponent)
									opponentNoteHit(daNote);

								daNote.active = daNote.visible = false;
								invalidateNote(daNote);
							}
							else if (canBeHit) {
								if(daNote.mustPress)
								{
									if(cpuControlled && !daNote.blockHit)
									{
										if(cpuHitNotes)
											goodNoteHit(daNote);
										else if(daNote.isSustainNote || daNote.strumTime <= Conductor.songPosition)
											goodNoteHit(daNote);
									}
								}
								else if (!daNote.hitByOpponent && !daNote.ignoreNote)
								{
									if(cpuHitNotes)
										opponentNoteHit(daNote);
									else if(daNote.wasGoodHit)
										opponentNoteHit(daNote);
								}
							}
							if (daNote.alive) {
								var strumGroup:FlxTypedGroup<StrumNote> = playerStrums;
								if(!daNote.mustPress) strumGroup = opponentStrums;

								var strum:StrumNote = strumGroup.members[daNote.noteData];
								daNote.followStrumNote(strum, fakeCrochet, songSpeed);
								if(canBeHit && daNote.isSustainNote && strum.sustainReduce) daNote.clipToStrumNote(strum);

								if (hideOverlapped > 0) {
									availNoteData = daNote.noteData + (daNote.mustPress ? 4 : 0);
									dist[availNoteData] = 0.45 * (Conductor.songPosition - daNote.strumTime) * songSpeed;
									iDist[availNoteData] = dist[availNoteData] - lDist[availNoteData];
									daNote.visible = prevSus[availNoteData] != currSus[availNoteData] || Math.abs(iDist[availNoteData]) >= hideOverlapped;
									if (daNote.visible) {
										lDist[availNoteData] = dist[availNoteData];
										#if !flash
										if (ClientPrefs.data.noteShaders) {
											daNote.rgbShader.enabled = true;
											daNote.defaultRGB();
										}
										#end
									} else {
										#if !flash
										daNote.rgbShader.enabled = false;
										#end
									}
									prevSus[availNoteData] = currSus[availNoteData];
								}
							}

							i--;
						}
					}
					else
					{
						notes.forEachAlive(function(daNote:Note)
						{
							daNote.canBeHit = false;
							daNote.wasGoodHit = false;
						});
					}
				}
			}
		}

		if (frameCount % 60 == 0) trace('[DEBUG] Before unspawnNotes check: unspawnNotes.length=${unspawnNotes.length}, unspawnNotes[0]=${unspawnNotes[0] != null ? "not null" : "null"}');

		if (unspawnNotes[0] != null)
		{
			if (lDist.length == 0) {
				lDist.resize(8); dist.resize(8); iDist.resize(8);
				currSus.resize(8); prevSus.resize(8);
			}

			// H-Slice per-frame setup
			timeout = nanoPosition ? CoolUtil.getNanoTime() : Timer.stamp();
			lDist = []; dist = [];
			lDist.resize(8); dist.resize(8);
			fixedPosition = Conductor.songPosition - ClientPrefs.data.noteOffset;
			limitCount = notes.countLiving();

			fastSkipRegularNotes(fixedPosition);

			var time:Float = spawnTime;
			if(songSpeed < 1) time = Math.max(spawnTime / songSpeed, Conductor.stepCrochet);
			else time /= songSpeed;
			if(unspawnNotes[0].multSpeed < 1) time /= unspawnNotes[0].multSpeed;

			while (unspawnNotes.length > 0 && unspawnNotes[0].strumTime - Conductor.songPosition < time)
			{
				var note:CastNote = unspawnNotes[0];
				if (frameCount % 60 == 0) trace('[DEBUG] While loop: unspawnNotes.length=${unspawnNotes.length}, note.strumTime=${note.strumTime}, songPosition=${Conductor.songPosition}, time=$time');

				if (limitNotes > 0 && limitCount >= limitNotes) break;

				initSpawnInfo(note);

				// H-Slice-style gates
				canBeHit = fixedPosition > note.strumTime;
				tooLate = fixedPosition > note.strumTime + noteKillOffset;
				noteJudge = castHold ? tooLate : canBeHit;
				timeLimit = (nanoPosition ? CoolUtil.getNanoTime() : Timer.stamp()) - timeout < shownRealTime;

				isCanPass = !skipSpawnNote || (keepNotes ? !tooLate : timeLimit);

				if (showAfter) {
					if (!showAgain && !canBeHit) {
						showAgain = true;
						lDist = []; dist = [];
						lDist.resize(8); dist.resize(8);
						timeout = nanoPosition ? CoolUtil.getNanoTime() : Timer.stamp();
					}
				}

				if (note.cmpSpam != null) {
					spamNotes.push({
						remaining: (note.cmpSpam[0]),
						density: note.cmpSpam[1],
						seedNote: note
					});

					note.cmpSpam = null;
					spamSpawn();
				} else {
					if (showNotes || castHold) {
						// H-Slice betterRecycle logic
						var castNote:CastNote = note;
						if (betterRecycle) {
							dunceNote = notes.spawnNote(castNote);
						} else {
							dunceNote = notes.recycle(Note).recycleNote(castNote);
						}
						dunceNote.spawned = true;

						// H-Slice hideOverlapped visibility logic
						strumGroup = dunceNote.mustPress ? playerStrums : opponentStrums;
						dunceNote.strum = strumGroup.members[dunceNote.noteData];
						dist[availNoteData] = 0.45 * (Conductor.songPosition - dunceNote.strumTime) * songSpeed;

						if (hideOverlapped > 0) {
							iDist[availNoteData] = dist[availNoteData] - lDist[availNoteData];
							dunceNote.visible = prevSus[availNoteData] != currSus[availNoteData] || Math.abs(iDist[availNoteData]) >= hideOverlapped;
							if (dunceNote.visible) {
								lDist[availNoteData] = dist[availNoteData];
								#if !flash
								if (ClientPrefs.data.noteShaders) {
									dunceNote.rgbShader.enabled = true;
									dunceNote.defaultRGB();
									if (dunceNote.hitCausesMiss) {
										dunceNote.rgbShader.r = 0xFF101010;
										dunceNote.rgbShader.g = 0xFFFF0000;
										dunceNote.rgbShader.b = 0xFF990022;
									}
								}
								#end
							} else {
								#if !flash
								dunceNote.rgbShader.enabled = false;
								#end
							}
						} else {
							dunceNote.visible = true;
						}

						if (spawnNoteEvent) {
							callOnLuas('onSpawnNote', [notes.members.indexOf(dunceNote), dunceNote.noteData, dunceNote.noteType, dunceNote.isSustainNote, dunceNote.strumTime]);
							callOnHScript('onSpawnNote', [dunceNote]);
						}
						limitCount++;
						shownCnt++;
					} else {
						skipNote(note);
					}
				}

				unspawnNotes.splice(0, 1);
			}

			if (frameCount % 60 == 0) trace('[DEBUG] After while loop: unspawnNotes.length=${unspawnNotes.length}, notes.countLiving()=${notes.countLiving()}');

			// H-Slice post-loop processing
			safeTime = ((nanoPosition ? CoolUtil.getNanoTime() : Timer.stamp()) - timeout) / shownRealTime * 100;
		}

		// H-Slice post-spawn sorting
		if (sortingWay == 1) {
			if (fastSort) notes.fasterSort();
			else noteSortShortCut();
		} else if (sortingWay >= 3) {
			noteSort();
		}

		if (generatedMusic)
		{
			if (!processFirst) {
				if(!inCutscene)
				{
					if(!cpuControlled)
						keysCheck();
					else
						playerDance();

					if (notes.length > 0)
					{
						if (startedCountdown)
						{
							var fakeCrochet:Float = (60 / SONG.bpm) * 1000;
							var i:Int = notes.length - 1;
							var daNote:Note;

							while (i >= 0)
							{
								daNote = notes.members[i];
								if (daNote == null || !daNote.exists) continue;

								//NOTE to SuperHero: canBeHit and tooLate are already defined, use them.
								canBeHit = Conductor.songPosition - daNote.strumTime > 0;
								tooLate = Conductor.songPosition - daNote.strumTime > noteKillOffset;
								if (tooLate) {
									// Kill extremely late notes and cause misses
									if (daNote.mustPress && !cpuControlled && !daNote.ignoreNote && !endingSong && (daNote.tooLate || !daNote.wasGoodHit))
										noteMiss(daNote);
									else if (!daNote.mustPress && !daNote.hitByOpponent)
										opponentNoteHit(daNote);

									daNote.active = daNote.visible = false;
									invalidateNote(daNote);
								}
								else if (canBeHit) {
									if(daNote.mustPress)
									{
										if(cpuControlled && !daNote.blockHit)
										{
											if(cpuHitNotes)
												goodNoteHit(daNote); // Fast hit notes
											else if(daNote.isSustainNote || daNote.strumTime <= Conductor.songPosition)
												goodNoteHit(daNote); // Normal hit notes
										}
									}
									else if (!daNote.hitByOpponent && !daNote.ignoreNote)
									{
										if(cpuHitNotes)
											opponentNoteHit(daNote); // Fast hit notes
										else if(daNote.wasGoodHit)
											opponentNoteHit(daNote); // Normal hit notes
									}
								}
								//IF the note is still alive, THEN we can make it follow the strum
								if (daNote.alive) {
									var strumGroup:FlxTypedGroup<StrumNote> = playerStrums;
									if(!daNote.mustPress) strumGroup = opponentStrums;

									var strum:StrumNote = strumGroup.members[daNote.noteData];
									daNote.followStrumNote(strum, fakeCrochet, songSpeed);
									if(canBeHit && daNote.isSustainNote && strum.sustainReduce) daNote.clipToStrumNote(strum);

									// H-Slice hideOverlapped visibility
									if (hideOverlapped > 0) {
										availNoteData = daNote.noteData + (daNote.mustPress ? 4 : 0);
										dist[availNoteData] = 0.45 * (Conductor.songPosition - daNote.strumTime) * songSpeed;
										iDist[availNoteData] = dist[availNoteData] - lDist[availNoteData];
										daNote.visible = prevSus[availNoteData] != currSus[availNoteData] || Math.abs(iDist[availNoteData]) >= hideOverlapped;
										if (daNote.visible) {
											lDist[availNoteData] = dist[availNoteData];
											#if !flash
											if (ClientPrefs.data.noteShaders) {
												daNote.rgbShader.enabled = true;
												daNote.defaultRGB();
											}
											#end
										} else {
											#if !flash
											daNote.rgbShader.enabled = false;
											#end
										}
										prevSus[availNoteData] = currSus[availNoteData];
									}
								}

								i--;
							}
						}
						else
						{
							notes.forEachAlive(function(daNote:Note)
							{
								daNote.canBeHit = false;
								daNote.wasGoodHit = false;
							});
						}
					}
				}
			}

			checkEventNote();
		}

		#if debug
		if(!endingSong && !startingSong) {
			if (FlxG.keys.justPressed.ONE) {
				KillNotes();
				FlxG.sound.music.onComplete();
			}
			if(FlxG.keys.justPressed.TWO) { //Go 10 seconds into the future :O
				setSongTime(Conductor.songPosition + 10000);
				clearNotesBefore(Conductor.songPosition);
			}
		}
		#end

		setOnScripts('botPlay', cpuControlled);
		callOnScripts('onUpdatePost', [elapsed]);
	}

	// Health icon updaters
	public dynamic function updateIconsScale(elapsed:Float)
	{
		var mult:Float = FlxMath.lerp(1, iconP1.scale.x, Math.exp(-elapsed * 9 * playbackRate));
		iconP1.scale.set(mult, mult);
		iconP1.updateHitbox();
		iconP1.y = healthBar.y + (healthBar.height - iconP1.height) / 2;
		iconP1.origin.set(iconP1.width / 2, iconP1.height / 2);

		var mult:Float = FlxMath.lerp(1, iconP2.scale.x, Math.exp(-elapsed * 9 * playbackRate));
		iconP2.scale.set(mult, mult);
		iconP2.updateHitbox();
		iconP2.y = healthBar.y + (healthBar.height - iconP2.height) / 2;
		iconP2.origin.set(iconP2.width / 2, iconP2.height / 2);
	}

	public dynamic function updateIconsPosition()
	{
		var iconOffset:Int = 26;
		iconP1.x = healthBar.barCenter + (iconP1.width * iconP1.scale.x - iconP1.width) / 2 - iconOffset;
		iconP2.x = healthBar.barCenter - (iconP2.width * iconP2.scale.x) / 2 - iconOffset * 2;
		iconP1.y = healthBar.y + (healthBar.height - iconP1.height) / 2;
		iconP2.y = healthBar.y + (healthBar.height - iconP2.height) / 2;
	}

	var iconsAnimations:Bool = true;
	function set_health(value:Float):Float // You can alter how icon animations work here
	{
		value = FlxMath.roundDecimal(value, 5); //Fix Float imprecision
		if(!iconsAnimations || healthBar == null || !healthBar.enabled || healthBar.valueFunction == null)
		{
			health = value;
			return health;
		}

		// update health bar
		health = value;

		if (healthBar.bounds.max != null)
			health = Math.max(healthBar.bounds.min, Math.min(health, healthBar.bounds.max));
		var newPercent:Null<Float> = FlxMath.remapToRange(FlxMath.bound(healthBar.valueFunction(), healthBar.bounds.min, healthBar.bounds.max), healthBar.bounds.min, healthBar.bounds.max, 0, 100);
		healthBar.percent = (newPercent != null ? newPercent : 0);

		var healthPercent = healthBar.percent;

		if (healthPercent <= 20)
		{
			iconP1.setIconState('lose');
		}
		else if (healthPercent >= 80)
		{
			var winPath = 'icons/' + iconP1.getCharacter() + '-win';
			if (Paths.fileExists('images/' + winPath + '.png', IMAGE))
				iconP1.setIconState('win');
			else
				iconP1.setIconState('normal');
		}
		else
		{
			iconP1.setIconState('normal');
		}

		if (healthPercent >= 80)
		{
			iconP2.setIconState('lose');
		}
		else if (healthPercent <= 20)
		{
			var winPath = 'icons/' + iconP2.getCharacter() + '-win';
			if (Paths.fileExists('images/' + winPath + '.png', IMAGE))
				iconP2.setIconState('win');
			else
				iconP2.setIconState('normal');
		}
		else
		{
			iconP2.setIconState('normal');
		}

		return health;
	}

	function openPauseMenu()
	{
		FlxG.camera.followLerp = 0;
		persistentUpdate = false;
		persistentDraw = true;
		paused = true;

		if(FlxG.sound.music != null) {
			FlxG.sound.music.pause();
			vocals.pause();
			opponentVocals.pause();
		}
		if(!cpuControlled)
		{
			for (note in playerStrums)
				if(note.animation.curAnim != null && note.animation.curAnim.name != 'static')
				{
					note.playAnim('static');
					note.resetAnim = 0;
				}
		}
		openSubState(new PauseSubState());

		#if DISCORD_ALLOWED
		if(autoUpdateRPC) DiscordClient.changePresence(detailsPausedText, SONG.song + " (" + storyDifficultyText + ")", iconP2.getCharacter());
		#end
	}

	function openChartEditor()
	{
		canResync = false;
		FlxG.camera.followLerp = 0;
		persistentUpdate = false;
		chartingMode = true;
		paused = true;

		if(FlxG.sound.music != null)
			FlxG.sound.music.stop();
		if(vocals != null)
			vocals.pause();
		if(opponentVocals != null)
			opponentVocals.pause();

		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Chart Editor", null, null, true);
		DiscordClient.resetClientID();
		#end

		MusicBeatState.switchState(new ChartingState());
	}

	function openCharacterEditor()
	{
		canResync = false;
		FlxG.camera.followLerp = 0;
		persistentUpdate = false;
		paused = true;

		if(FlxG.sound.music != null)
			FlxG.sound.music.stop();
		if(vocals != null)
			vocals.pause();
		if(opponentVocals != null)
			opponentVocals.pause();

		#if DISCORD_ALLOWED DiscordClient.resetClientID(); #end
		MusicBeatState.switchState(new CharacterEditorState(SONG.player2));
	}

	public var isDead:Bool = false; //Don't mess with this on Lua!!!
	public var gameOverTimer:FlxTimer;
	function doDeathCheck(?skipHealthCheck:Bool = false) {
		if (((skipHealthCheck && instakillOnMiss) || health <= 0) && !practiceMode && !isDead && gameOverTimer == null)
		{
			var ret:Dynamic = callOnScripts('onGameOver', null, true);
			if(ret != LuaUtils.Function_Stop)
			{
				FlxG.animationTimeScale = 1;
				boyfriend.stunned = true;
				deathCounter++;

				paused = true;
				canResync = false;
				canPause = false;
				#if VIDEOS_ALLOWED
				if(videoCutscene != null)
				{
					videoCutscene.destroy();
					videoCutscene = null;
				}
				#end

				persistentUpdate = false;
				persistentDraw = false;
				FlxTimer.globalManager.clear();
				FlxTween.globalManager.clear();
				FlxG.camera.setFilters([]);

				if(GameOverSubstate.deathDelay > 0)
				{
					gameOverTimer = new FlxTimer().start(GameOverSubstate.deathDelay, function(_)
					{
						vocals.stop();
						opponentVocals.stop();
						FlxG.sound.music.stop();
						openSubState(new GameOverSubstate(boyfriend));
						gameOverTimer = null;
					});
				}
				else
				{
					vocals.stop();
					opponentVocals.stop();
					FlxG.sound.music.stop();
					openSubState(new GameOverSubstate(boyfriend));
				}

				// MusicBeatState.switchState(new GameOverState(boyfriend.getScreenPosition().x, boyfriend.getScreenPosition().y));

				#if DISCORD_ALLOWED
				// Game Over doesn't get his its variable because it's only used here
				if(autoUpdateRPC) DiscordClient.changePresence("Game Over - " + detailsText, SONG.song + " (" + storyDifficultyText + ")", iconP2.getCharacter());
				#end
				isDead = true;
				return true;
			}
		}
		return false;
	}

	public function checkEventNote() {
		eventsCalledThisFrame = 0;

		while(eventNotes.length > 0) {
			var leStrumTime:Float = eventNotes[0].strumTime;
			if(Conductor.songPosition < leStrumTime) {
				return;
			}

			// Check eventCallCount limit
			if (ClientPrefs.data.eventCallCount == 0) {
				eventNotes.shift();
				continue;
			}
			if (ClientPrefs.data.eventCallCount != -1 && eventsCalledThisFrame >= eventCallCount) {
				eventNotes.shift();
				continue;
			}

			var value1:String = '';
			if(eventNotes[0].value1 != null)
				value1 = eventNotes[0].value1;

			var value2:String = '';
			if(eventNotes[0].value2 != null)
				value2 = eventNotes[0].value2;

			triggerEvent(eventNotes[0].event, value1, value2, leStrumTime);
			eventsCalledThisFrame++;
			eventNotes.shift();
		}
	}

	public function triggerEvent(eventName:String, value1:String, value2:String, strumTime:Float) {
		var flValue1:Null<Float> = Std.parseFloat(value1);
		var flValue2:Null<Float> = Std.parseFloat(value2);
		if(Math.isNaN(flValue1)) flValue1 = null;
		if(Math.isNaN(flValue2)) flValue2 = null;

		switch(eventName) {
			case 'Hey!':
				var value:Int = 2;
				switch(value1.toLowerCase().trim()) {
					case 'bf' | 'boyfriend' | '0':
						value = 0;
					case 'gf' | 'girlfriend' | '1':
						value = 1;
				}

				if(flValue2 == null || flValue2 <= 0) flValue2 = 0.6;

				if(value != 0) {
					if(dad.curCharacter.startsWith('gf')) { //Tutorial GF is actually Dad! The GF is an imposter!! ding ding ding ding ding ding ding, dindinding, end my suffering
						dad.playAnim('cheer', true);
						dad.specialAnim = true;
						dad.heyTimer = flValue2;
					} else if (gf != null) {
						gf.playAnim('cheer', true);
						gf.specialAnim = true;
						gf.heyTimer = flValue2;
					}
				}
				if(value != 1) {
					boyfriend.playAnim('hey', true);
					boyfriend.specialAnim = true;
					boyfriend.heyTimer = flValue2;
				}

			case 'Set GF Speed':
				if(flValue1 == null || flValue1 < 1) flValue1 = 1;
				gfSpeed = Math.round(flValue1);

			case 'Add Camera Zoom':
				if(ClientPrefs.data.camZooms && FlxG.camera.zoom < 1.35) {
					if(flValue1 == null) flValue1 = 0.015;
					if(flValue2 == null) flValue2 = 0.03;

					FlxG.camera.zoom += flValue1;
					camHUD.zoom += flValue2;
				}

			case 'Play Animation':
				//trace('Anim to play: ' + value1);
				var char:Character = dad;
				switch(value2.toLowerCase().trim()) {
					case 'bf' | 'boyfriend':
						char = boyfriend;
					case 'gf' | 'girlfriend':
						char = gf;
					default:
						if(flValue2 == null) flValue2 = 0;
						switch(Math.round(flValue2)) {
							case 1: char = boyfriend;
							case 2: char = gf;
						}
				}

				if (char != null)
				{
					char.playAnim(value1, true);
					char.specialAnim = true;
				}

			case 'Camera Follow Pos':
				if(camFollow != null)
				{
					isCameraOnForcedPos = false;
					if(flValue1 != null || flValue2 != null)
					{
						isCameraOnForcedPos = true;
						if(flValue1 == null) flValue1 = 0;
						if(flValue2 == null) flValue2 = 0;
						camFollow.x = flValue1;
						camFollow.y = flValue2;
					}
				}

			case 'Camera Bopping':
				var interval:Int = Std.parseInt(value1);
				if (Math.isNaN(interval)) interval = 4;
				var intensity:Float = Std.parseFloat(value2);
				if (Math.isNaN(intensity)) intensity = 1;

				camZoomingMult = intensity;
				camZoomingInterval = interval;
				if (interval != 4) usingBopIntervalEvent = true;
				else usingBopIntervalEvent = false;

			case 'Alt Idle Animation':
				var char:Character = dad;
				switch(value1.toLowerCase().trim()) {
					case 'gf' | 'girlfriend':
						char = gf;
					case 'boyfriend' | 'bf':
						char = boyfriend;
					default:
						var val:Int = Std.parseInt(value1);
						if(Math.isNaN(val)) val = 0;

						switch(val) {
							case 1: char = boyfriend;
							case 2: char = gf;
						}
				}

				if (char != null)
				{
					char.idleSuffix = value2;
					char.recalculateDanceIdle();
				}

			case 'Screen Shake':
				var valuesArray:Array<String> = [value1, value2];
				var targetsArray:Array<FlxCamera> = [camGame, camHUD];
				for (i in 0...targetsArray.length) {
					var split:Array<String> = valuesArray[i].split(',');
					var duration:Float = 0;
					var intensity:Float = 0;
					if(split[0] != null) duration = Std.parseFloat(split[0].trim());
					if(split[1] != null) intensity = Std.parseFloat(split[1].trim());
					if(Math.isNaN(duration)) duration = 0;
					if(Math.isNaN(intensity)) intensity = 0;

					if(duration > 0 && intensity != 0) {
						targetsArray[i].shake(intensity, duration);
					}
				}

			case 'Change Character':
				var charType:Int = 0;
				switch(value1.toLowerCase().trim()) {
					case 'gf' | 'girlfriend':
						charType = 2;
					case 'dad' | 'opponent':
						charType = 1;
					default:
						charType = Std.parseInt(value1);
						if(Math.isNaN(charType)) charType = 0;
				}

				switch(charType) {
					case 0:
						if(boyfriend.curCharacter != value2) {
							if(!boyfriendMap.exists(value2)) {
								addCharacterToList(value2, charType);
							}

							var lastAlpha:Float = boyfriend.alpha;
							boyfriend.alpha = 0.00001;
							boyfriend = boyfriendMap.get(value2);
							boyfriend.alpha = lastAlpha;
							iconP1.changeIcon(boyfriend.healthIcon);
						}
						setOnScripts('boyfriendName', boyfriend.curCharacter);

					case 1:
						if(dad.curCharacter != value2) {
							if(!dadMap.exists(value2)) {
								addCharacterToList(value2, charType);
							}

							var wasGf:Bool = dad.curCharacter.startsWith('gf-') || dad.curCharacter == 'gf';
							var lastAlpha:Float = dad.alpha;
							dad.alpha = 0.00001;
							dad = dadMap.get(value2);
							if(!dad.curCharacter.startsWith('gf-') && dad.curCharacter != 'gf') {
								if(wasGf && gf != null) {
									gf.visible = true;
								}
							} else if(gf != null) {
								gf.visible = false;
							}
							dad.alpha = lastAlpha;
							iconP2.changeIcon(dad.healthIcon);
						}
						setOnScripts('dadName', dad.curCharacter);

					case 2:
						if(gf != null)
						{
							if(gf.curCharacter != value2)
							{
								if(!gfMap.exists(value2)) {
									addCharacterToList(value2, charType);
								}

								var lastAlpha:Float = gf.alpha;
								gf.alpha = 0.00001;
								gf = gfMap.get(value2);
								gf.alpha = lastAlpha;
							}
							setOnScripts('gfName', gf.curCharacter);
						}
				}
				reloadHealthBarColors();

			case 'Change Scroll Speed':
				if (songSpeedType != "constant")
				{
					if(flValue1 == null) flValue1 = 1;
					if(flValue2 == null) flValue2 = 0;

					var newValue:Float = SONG.speed * ClientPrefs.getGameplaySetting('scrollspeed') * flValue1;
					if(flValue2 <= 0)
						songSpeed = newValue;
					else
						songSpeedTween = FlxTween.tween(this, {songSpeed: newValue}, flValue2 / playbackRate, {ease: FlxEase.linear, onComplete:
							function (twn:FlxTween)
							{
								songSpeedTween = null;
							}
						});
				}

			case 'Set Property':
				try
				{
					var trueValue:Dynamic = value2.trim();
					if (trueValue == 'true' || trueValue == 'false') trueValue = trueValue == 'true';
					else if (flValue2 != null) trueValue = flValue2;
					else trueValue = value2;

					var split:Array<String> = value1.split('.');
					if(split.length > 1) {
						LuaUtils.setVarInArray(LuaUtils.getPropertyLoop(split), split[split.length-1], trueValue);
					} else {
						LuaUtils.setVarInArray(this, value1, trueValue);
					}
				}
				catch(e:Dynamic)
				{
					if (luaDebugger) LuaDebugger.log('ERROR ("Set Property" Event) - ' + e.message, "ERROR");
					if (haxeDebugger) HaxeDebugger.log('ERROR ("Set Property" Event) - ' + e.message, "ERROR");

					var len:Int = e.message.indexOf('\n') + 1;
					if(len <= 0) len = e.message.length;
					#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
					addTextToDebug('ERROR ("Set Property" Event) - ' + e.message.substr(0, len), FlxColor.RED);
					#else
					FlxG.log.warn('ERROR ("Set Property" Event) - ' + e.message.substr(0, len));
					#end
				}

			case 'Play Sound':
				if(flValue2 == null) flValue2 = 1;
				FlxG.sound.play(Paths.sound(value1), flValue2);
		}

		stagesFunc(function(stage:BaseStage) stage.eventCalled(eventName, value1, value2, flValue1, flValue2, strumTime));
		callOnScripts('onEvent', [eventName, value1, value2, strumTime]);
	}

	public function moveCameraSection(?sec:Null<Int>):Void {
		if(sec == null) sec = curSection;
		if(sec < 0) sec = 0;

		if(SONG.notes[sec] == null) return;

		if (gf != null && SONG.notes[sec].gfSection)
		{
			moveCameraToGirlfriend();
			callOnScripts('onMoveCamera', ['gf']);
			return;
		}

		var isDad:Bool = (SONG.notes[sec].mustHitSection != true);
		moveCamera(isDad);
		if (isDad)
			callOnScripts('onMoveCamera', ['dad']);
		else
			callOnScripts('onMoveCamera', ['boyfriend']);
	}

	public function moveCameraToGirlfriend()
	{
		camFollow.setPosition(gf.getMidpoint().x, gf.getMidpoint().y);
		camFollow.x += gf.cameraPosition[0] + girlfriendCameraOffset[0];
		camFollow.y += gf.cameraPosition[1] + girlfriendCameraOffset[1];
		tweenCamIn();
	}

	var cameraTwn:FlxTween;
	public function moveCamera(isDad:Bool)
	{
		if(isDad)
		{
			if(dad == null) return;
			camFollow.setPosition(dad.getMidpoint().x + 150, dad.getMidpoint().y - 100);
			camFollow.x += dad.cameraPosition[0] + opponentCameraOffset[0];
			camFollow.y += dad.cameraPosition[1] + opponentCameraOffset[1];
			tweenCamIn();
		}
		else
		{
			if(boyfriend == null) return;
			camFollow.setPosition(boyfriend.getMidpoint().x - 100, boyfriend.getMidpoint().y - 100);
			camFollow.x -= boyfriend.cameraPosition[0] - boyfriendCameraOffset[0];
			camFollow.y += boyfriend.cameraPosition[1] + boyfriendCameraOffset[1];

			if (songName == 'tutorial' && cameraTwn == null && FlxG.camera.zoom != 1)
			{
				cameraTwn = FlxTween.tween(FlxG.camera, {zoom: 1}, (Conductor.stepCrochet * 4 / 1000), {ease: FlxEase.elasticInOut, onComplete:
					function (twn:FlxTween)
					{
						cameraTwn = null;
					}
				});
			}
		}
	}

	public function tweenCamIn() {
		if (songName == 'tutorial' && cameraTwn == null && FlxG.camera.zoom != 1.3) {
			cameraTwn = FlxTween.tween(FlxG.camera, {zoom: 1.3}, (Conductor.stepCrochet * 4 / 1000), {ease: FlxEase.elasticInOut, onComplete:
				function (twn:FlxTween) {
					cameraTwn = null;
				}
			});
		}
	}

	public function finishSong(?ignoreNoteOffset:Bool = false):Void
	{
		updateTime = false;
		FlxG.sound.music.volume = 0;

		vocals.volume = 0;
		vocals.pause();
		opponentVocals.volume = 0;
		opponentVocals.pause();

		if(ClientPrefs.data.noteOffset <= 0 || ignoreNoteOffset) {
			endCallback();
		} else {
			finishTimer = new FlxTimer().start(ClientPrefs.data.noteOffset / 1000, function(tmr:FlxTimer) {
				endCallback();
			});
		}
	}

	public var transitioning = false;
	public function endSong()
	{
		//Should kill you if you tried to cheat
		if(!startingSong)
		{
			notes.forEachAlive(function(daNote:Note)
			{
				if(daNote.strumTime < songLength - Conductor.safeZoneOffset)
					health -= 0.05 * healthLoss;
			});
			for (daNote in unspawnNotes)
			{
				if(daNote != null && daNote.strumTime < songLength - Conductor.safeZoneOffset)
					health -= 0.05 * healthLoss;
			}

			if(doDeathCheck()) {
				return false;
			}
		}

		timeBar.visible = false;
		timeTxt.visible = false;
		canPause = false;
		endingSong = true;
		camZooming = false;
		inCutscene = false;
		updateTime = false;

		deathCounter = 0;
		seenCutscene = false;

		#if ACHIEVEMENTS_ALLOWED
		var weekNoMiss:String = WeekData.getWeekFileName() + '_nomiss';
		checkForAchievement([weekNoMiss, 'ur_bad', 'ur_good', 'hype', 'two_keys', 'toastie' #if BASE_GAME_FILES, 'debugger' #end]);
		#end

		var ret:Dynamic = callOnScripts('onEndSong', null, true);
		if(ret != LuaUtils.Function_Stop && !transitioning)
		{
			#if !switch
			var percent:Float = ratingPercent;
			if(Math.isNaN(percent)) percent = 0;
			if (!cpuControlled && !practiceMode) Highscore.saveScore(Song.loadedSongName, songScore, storyDifficulty, percent);
			#end
			playbackRate = 1;

			if (chartingMode)
			{
				openChartEditor();
				return false;
			}

			if (isStoryMode)
			{
				campaignScore += songScore;
				campaignMisses += songMisses;

				storyPlaylist.remove(storyPlaylist[0]);

				if (storyPlaylist.length <= 0)
				{
					Mods.loadTopMod();
					FlxG.sound.playMusic(Paths.music('freakyMenu'));
					#if DISCORD_ALLOWED DiscordClient.resetClientID(); #end

					canResync = false;
					MusicBeatState.switchState(new StoryMenuState());

					// if ()
					if(!ClientPrefs.getGameplaySetting('practice') && !ClientPrefs.getGameplaySetting('botplay')) {
						StoryMenuState.weekCompleted.set(WeekData.weeksList[storyWeek], true);
						if (!cpuControlled && !practiceMode) Highscore.saveWeekScore(WeekData.getWeekFileName(), campaignScore, storyDifficulty);

						FlxG.save.data.weekCompleted = StoryMenuState.weekCompleted;
						FlxG.save.flush();
					}
					changedDifficulty = false;
				}
				else
				{
					var difficulty:String = Difficulty.getFilePath();

					trace('LOADING NEXT SONG');
					trace(Paths.formatToSongPath(storyPlaylist[0]) + difficulty);

					FlxTransitionableState.skipNextTransIn = true;
					FlxTransitionableState.skipNextTransOut = true;
					prevCamFollow = camFollow;

					Song.loadFromJson(storyPlaylist[0] + difficulty, storyPlaylist[0]);
					FlxG.sound.music.stop();

					canResync = false;
					LoadingState.prepareToSong();
					LoadingState.loadAndSwitchState(new PlayState(), false, false);
				}
			}
			else
			{
				trace('WENT BACK TO FREEPLAY??');
				Mods.loadTopMod();
				#if DISCORD_ALLOWED DiscordClient.resetClientID(); #end

				canResync = false;
				MusicBeatState.switchState(new FreeplayState());
				FlxG.sound.playMusic(Paths.music('freakyMenu'));
				changedDifficulty = false;
			}
			transitioning = true;
		}
		loaded = false;
		return true;
	}

	public function KillNotes() {
		while(notes.length > 0) {
			var daNote:Note = notes.members[0];
			daNote.active = false;
			daNote.visible = false;
			invalidateNote(daNote);
		}
		unspawnNotes = [];
		eventNotes = [];
		spamNotes = [];
	}

	public var totalPlayed:Int = 0;
	public var totalNotesHit:Float = 0.0;

	public var showCombo:Bool = false;
	public var showComboNum:Bool = true;
	public var showRating:Bool = true;

	// Stores Ratings and Combo Sprites in a group
	public var comboGroup:FlxSpriteGroup;
	// Stores Ratings and Combo Sprites in a group
	public var popUpGroup:FlxTypedGroup<FlxBasic>;
	// Stores HUD Objects in a Group
	public var uiGroup:FlxSpriteGroup;
	// Stores Note Objects in a Group
	public var noteGroup:FlxTypedGroup<FlxBasic>;

	private function cachePopUpScore()
	{
		var uiFolder:String = "";
		if (stageUI != "normal")
			uiFolder = uiPrefix + "UI/";

		for (rating in ratingsData)
			Paths.image(uiFolder + rating.image + uiPostfix);
		for (i in 0...10)
			Paths.image(uiFolder + 'num' + i + uiPostfix);
	}

	private function popUpScore(note:Note = null):Void
	{
		var noteDiff:Float = Math.abs(note.strumTime - Conductor.songPosition + ClientPrefs.data.ratingOffset);
		vocals.volume = 1;

		if (!ClientPrefs.data.comboStacking && comboGroup.members.length > 0)
		{
			for (spr in comboGroup)
			{
				if(spr == null) continue;

				comboGroup.remove(spr);
				spr.destroy();
			}
		}

		var placement:Float = FlxG.width * 0.35;
		var rating:FlxSprite = new FlxSprite();
		var score:Int = 350;

		//tryna do MS based judgment due to popular demand
		var daRating:Rating = Conductor.judgeNote(ratingsData, noteDiff / playbackRate);

		totalNotesHit += daRating.ratingMod;
		note.ratingMod = daRating.ratingMod;
		if(!note.ratingDisabled) daRating.hits++;
		note.rating = daRating.name;
		score = daRating.score;

		if(daRating.noteSplash && !note.noteSplashData.disabled)
			spawnNoteSplashOnNote(note);

		songScore += score;
		if(!note.ratingDisabled)
		{
			songHits++;
			totalPlayed++;
			RecalculateRating(false);
		}

		var uiFolder:String = "";
		var antialias:Bool = ClientPrefs.data.antialiasing;
		if (stageUI != "normal")
		{
			uiFolder = uiPrefix + "UI/";
			antialias = !isPixelStage;
		}

		rating.loadGraphic(Paths.image(uiFolder + daRating.image + uiPostfix));
		rating.screenCenter();
		rating.x = placement - 40;
		rating.y -= 60;
		rating.acceleration.y = 550 * playbackRate * playbackRate;
		rating.velocity.y -= FlxG.random.int(140, 175) * playbackRate;
		rating.velocity.x -= FlxG.random.int(0, 10) * playbackRate;
		rating.visible = (!ClientPrefs.data.hideHud && showRating);
		rating.x += ClientPrefs.data.comboOffset[0];
		rating.y -= ClientPrefs.data.comboOffset[1];
		rating.antialiasing = antialias;

		var comboSpr:FlxSprite = new FlxSprite().loadGraphic(Paths.image(uiFolder + 'combo' + uiPostfix));
		comboSpr.screenCenter();
		comboSpr.x = placement;
		comboSpr.acceleration.y = FlxG.random.int(200, 300) * playbackRate * playbackRate;
		comboSpr.velocity.y -= FlxG.random.int(140, 160) * playbackRate;
		comboSpr.visible = (!ClientPrefs.data.hideHud && showCombo);
		comboSpr.x += ClientPrefs.data.comboOffset[0];
		comboSpr.y -= ClientPrefs.data.comboOffset[1];
		comboSpr.antialiasing = antialias;
		comboSpr.y += 60;
		comboSpr.velocity.x += FlxG.random.int(1, 10) * playbackRate;
		comboGroup.add(rating);

		if (!isPixelStage)
		{
			rating.setGraphicSize(Std.int(rating.width * 0.7));
			comboSpr.setGraphicSize(Std.int(comboSpr.width * 0.7));
		}
		else
		{
			rating.setGraphicSize(Std.int(rating.width * daPixelZoom * 0.85));
			comboSpr.setGraphicSize(Std.int(comboSpr.width * daPixelZoom * 0.85));
		}

		comboSpr.updateHitbox();
		rating.updateHitbox();

		var daLoop:Int = 0;
		var xThing:Float = 0;
		if (showCombo)
			comboGroup.add(comboSpr);

		var separatedScore:String = Std.string(combo).lpad('0', 3);
		for (i in 0...separatedScore.length)
		{
			var numScore:FlxSprite = new FlxSprite().loadGraphic(Paths.image(uiFolder + 'num' + Std.parseInt(separatedScore.charAt(i)) + uiPostfix));
			numScore.screenCenter();
			numScore.x = placement + (43 * daLoop) - 90 + ClientPrefs.data.comboOffset[2];
			numScore.y += 80 - ClientPrefs.data.comboOffset[3];

			if (!isPixelStage) numScore.setGraphicSize(Std.int(numScore.width * 0.5));
			else numScore.setGraphicSize(Std.int(numScore.width * daPixelZoom));
			numScore.updateHitbox();

			numScore.acceleration.y = FlxG.random.int(200, 300) * playbackRate * playbackRate;
			numScore.velocity.y -= FlxG.random.int(140, 160) * playbackRate;
			numScore.velocity.x = FlxG.random.float(-5, 5) * playbackRate;
			numScore.visible = !ClientPrefs.data.hideHud;
			numScore.antialiasing = antialias;

			//if (combo >= 10 || combo == 0)
			if(showComboNum)
				comboGroup.add(numScore);

			FlxTween.tween(numScore, {alpha: 0}, 0.2 / playbackRate, {
				onComplete: function(tween:FlxTween)
				{
					numScore.destroy();
				},
				startDelay: Conductor.crochet * 0.002 / playbackRate
			});

			daLoop++;
			if(numScore.x > xThing) xThing = numScore.x;
		}
		comboSpr.x = xThing + 50;
		FlxTween.tween(rating, {alpha: 0}, 0.2 / playbackRate, {
			startDelay: Conductor.crochet * 0.001 / playbackRate
		});

		FlxTween.tween(comboSpr, {alpha: 0}, 0.2 / playbackRate, {
			onComplete: function(tween:FlxTween)
			{
				comboSpr.destroy();
				rating.destroy();
			},
			startDelay: Conductor.crochet * 0.002 / playbackRate
		});
	}

	public var strumsBlocked:Array<Bool> = [];
	private function onKeyPress(event:KeyboardEvent):Void
	{

		var eventKey:FlxKey = event.keyCode;
		var key:Int = getKeyFromEvent(keysArray, eventKey);

		if (!controls.controllerMode)
		{
			#if debug
			//Prevents crash specifically on debug without needing to try catch shit
			@:privateAccess if (!FlxG.keys._keyListMap.exists(eventKey)) return;
			#end

			if(FlxG.keys.checkStatus(eventKey, JUST_PRESSED)) keyPressed(key);
		}
	}

	private function keyPressed(key:Int)
	{
		if(cpuControlled || paused || inCutscene || key < 0 || key >= playerStrums.length || !generatedMusic || endingSong || boyfriend.stunned) return;

		var ret:Dynamic = callOnScripts('onKeyPressPre', [key]);
		if(ret == LuaUtils.Function_Stop) return;

		// more accurate hit time for the ratings?
		var lastTime:Float = Conductor.songPosition;
		if(Conductor.songPosition >= 0) Conductor.songPosition = FlxG.sound.music.time + Conductor.offset;

		// obtain notes that the player can hit
		var plrInputNotes:Array<Note> = notes.members.filter(function(n:Note):Bool {
			var canHit:Bool = n != null && !strumsBlocked[n.noteData] && n.canBeHit && n.mustPress && !n.tooLate && !n.wasGoodHit && !n.blockHit;
			return canHit && !n.isSustainNote && n.noteData == key;
		});
		plrInputNotes.sort(sortHitNotes);

		if (plrInputNotes.length != 0) { // slightly faster than doing `> 0` lol
			var funnyNote:Note = plrInputNotes[0]; // front note

			if (plrInputNotes.length > 1) {
				var doubleNote:Note = plrInputNotes[1];

				if (doubleNote.noteData == funnyNote.noteData) {
					// if the note has a 0ms distance (is on top of the current note), kill it
					if (Math.abs(doubleNote.strumTime - funnyNote.strumTime) < 1.0)
						invalidateNote(doubleNote);
					else if (doubleNote.strumTime < funnyNote.strumTime)
					{
						// replace the note if its ahead of time (or at least ensure "doubleNote" is ahead)
						funnyNote = doubleNote;
					}
				}
			}
			goodNoteHit(funnyNote);
		}
		else
		{
			if (ClientPrefs.data.ghostTapping)
				callOnScripts('onGhostTap', [key]);
			else
				noteMissPress(key);
		}

		// Needed for the  "Just the Two of Us" achievement.
		//									- Shadow Mario
		if(!keysPressed.contains(key)) keysPressed.push(key);

		//more accurate hit time for the ratings? part 2 (Now that the calculations are done, go back to the time it was before for not causing a note stutter)
		Conductor.songPosition = lastTime;

		var spr:StrumNote = playerStrums.members[key];
		if(strumsBlocked[key] != true && spr != null && spr.animation.curAnim.name != 'confirm')
		{
			spr.playAnim('pressed');
			spr.resetAnim = 0;
		}
		callOnScripts('onKeyPress', [key]);
	}

	public static function sortHitNotes(a:Note, b:Note):Int
	{
		if (a.lowPriority && !b.lowPriority)
			return 1;
		else if (!a.lowPriority && b.lowPriority)
			return -1;

		return FlxSort.byValues(FlxSort.ASCENDING, a.strumTime, b.strumTime);
	}

	private function onKeyRelease(event:KeyboardEvent):Void
	{
		var eventKey:FlxKey = event.keyCode;
		var key:Int = getKeyFromEvent(keysArray, eventKey);
		if(!controls.controllerMode && key > -1) keyReleased(key);
	}

	private function keyReleased(key:Int)
	{
		if(cpuControlled || !startedCountdown || paused || key < 0 || key >= playerStrums.length) return;

		var ret:Dynamic = callOnScripts('onKeyReleasePre', [key]);
		if(ret == LuaUtils.Function_Stop) return;

		var spr:StrumNote = playerStrums.members[key];
		if(spr != null)
		{
			spr.playAnim('static');
			spr.resetAnim = 0;
		}
		callOnScripts('onKeyRelease', [key]);
	}

	public static function getKeyFromEvent(arr:Array<String>, key:FlxKey):Int
	{
		if(key != NONE)
		{
			for (i in 0...arr.length)
			{
				var note:Array<FlxKey> = Controls.instance.keyboardBinds[arr[i]];
				for (noteKey in note)
					if(key == noteKey)
						return i;
			}
		}
		return -1;
	}

	// Hold notes
	private function keysCheck():Void
	{
		// HOLDING
		var holdArray:Array<Bool> = [];
		var pressArray:Array<Bool> = [];
		var releaseArray:Array<Bool> = [];
		for (key in keysArray)
		{
			holdArray.push(controls.pressed(key));
			pressArray.push(controls.justPressed(key));
			releaseArray.push(controls.justReleased(key));
		}

		// TO DO: Find a better way to handle controller inputs, this should work for now
		if(controls.controllerMode && pressArray.contains(true))
			for (i in 0...pressArray.length)
				if(pressArray[i] && strumsBlocked[i] != true)
					keyPressed(i);

		if (startedCountdown && !inCutscene && !boyfriend.stunned && generatedMusic)
		{
			if (notes.length > 0) {
				for (n in notes) { // I can't do a filter here, that's kinda awesome
					var canHit:Bool = (n != null && !strumsBlocked[n.noteData] && n.canBeHit
						&& n.mustPress && !n.tooLate && !n.wasGoodHit && !n.blockHit);

					if (guitarHeroSustains)
						canHit = canHit && n.parent != null && n.parent.wasGoodHit;

					if (canHit && n.isSustainNote) {
						var released:Bool = !holdArray[n.noteData];

						if (!released)
							goodNoteHit(n);
					}
				}
			}

			if (!holdArray.contains(true) || endingSong)
				playerDance();

			#if ACHIEVEMENTS_ALLOWED
			else checkForAchievement(['oversinging']);
			#end
		}

		// TO DO: Find a better way to handle controller inputs, this should work for now
		if((controls.controllerMode || strumsBlocked.contains(true)) && releaseArray.contains(true))
			for (i in 0...releaseArray.length)
				if(releaseArray[i] || strumsBlocked[i] == true)
					keyReleased(i);
	}

	function noteMiss(daNote:Note):Void { //You didn't hit the key and let it go offscreen, also used by Hurt Notes
		//Dupe note remove
		notes.forEachAlive(function(note:Note) {
			if (daNote != note && daNote.mustPress && daNote.noteData == note.noteData && daNote.isSustainNote == note.isSustainNote && Math.abs(daNote.strumTime - note.strumTime) < 1)
				invalidateNote(note);
		});

		noteMissCommon(daNote.noteData, daNote);
		stagesFunc(function(stage:BaseStage) stage.noteMiss(daNote));
		var result:Dynamic = callOnLuas('noteMiss', [notes.members.indexOf(daNote), daNote.noteData, daNote.noteType, daNote.isSustainNote]);
		if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) callOnHScript('noteMiss', [daNote]);
	}

	function noteMissPress(direction:Int = 1):Void //You pressed a key when there was no notes to press for this key
	{
		if(ClientPrefs.data.ghostTapping) return; //fuck it

		noteMissCommon(direction);
		FlxG.sound.play(Paths.soundRandom('missnote', 1, 3), FlxG.random.float(0.1, 0.2));
		stagesFunc(function(stage:BaseStage) stage.noteMissPress(direction));
		callOnScripts('noteMissPress', [direction]);
	}

	function noteMissCommon(direction:Int, note:Note = null)
	{
		// score and data
		var subtract:Float = pressMissDamage;
		if(note != null) subtract = missHealth;

		// GUITAR HERO SUSTAIN CHECK LOL!!!!
		if (note != null && guitarHeroSustains && note.parent == null) {
			if(note.tail.length > 0) {
				note.alpha = 0.35;
				for(childNote in note.tail) {
					childNote.alpha = note.alpha;
					childNote.missed = true;
					childNote.canBeHit = false;
					childNote.ignoreNote = true;
					childNote.tooLate = true;
				}
				note.missed = true;
				note.canBeHit = false;

				//subtract += 0.385; // you take more damage if playing with this gameplay changer enabled.
				// i mean its fair :p -Crow
				subtract *= note.tail.length + 1;
				// i think it would be fair if damage multiplied based on how long the sustain is -[REDACTED]
			}

			if (note.missed)
				return;
		}
		if (note != null && guitarHeroSustains && note.parent != null && note.isSustainNote) {
			if (note.missed)
				return;

			var parentNote:Note = note.parent;
			if (parentNote.wasGoodHit && parentNote.tail.length > 0) {
				for (child in parentNote.tail) if (child != note) {
					child.missed = true;
					child.canBeHit = false;
					child.ignoreNote = true;
					child.tooLate = true;
				}
			}
		}

		if(instakillOnMiss)
		{
			vocals.volume = 0;
			opponentVocals.volume = 0;
			doDeathCheck(true);
		}

		var lastCombo:Int = combo;
		combo = 0;

		health -= subtract * healthLoss;
		songScore -= 10;
		if(!endingSong) songMisses++;
		totalPlayed++;
		RecalculateRating(true);

		// play character anims
		var char:Character = boyfriend;
		if((note != null && note.gfNote) || (SONG.notes[curSection] != null && SONG.notes[curSection].gfSection)) char = gf;

		if(char != null && (note == null || !note.noMissAnimation) && char.hasMissAnimations)
		{
			var postfix:String = '';
			if(note != null) postfix = note.animSuffix;

			var animToPlay:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length-1, direction)))] + 'miss' + postfix;
			char.playAnim(animToPlay, true);

			if(char != gf && lastCombo > 5 && gf != null && gf.hasAnimation('sad'))
			{
				gf.playAnim('sad');
				gf.specialAnim = true;
			}
		}
		vocals.volume = 0;
	}

	function opponentNoteHit(note:Note):Void
	{
		var result:Dynamic = callOnLuas('opponentNoteHitPre', [notes.members.indexOf(note), Math.abs(note.noteData), note.noteType, note.isSustainNote]);
		if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) result = callOnHScript('opponentNoteHitPre', [note]);

		if(result == LuaUtils.Function_Stop) return;

		if (songName != 'tutorial')
			camZooming = true;

		if(note.noteType == 'Hey!' && dad.hasAnimation('hey'))
		{
			dad.playAnim('hey', true);
			dad.specialAnim = true;
			dad.heyTimer = 0.6;
		}
		else if(!note.noAnimation)
		{
			var char:Character = dad;
			var animToPlay:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length-1, note.noteData)))] + note.animSuffix;
			if(note.gfNote) char = gf;

			if(char != null)
			{
				var canPlay:Bool = true;
				if(note.isSustainNote)
				{
					var holdAnim:String = animToPlay + '-hold';
					if(char.animation.exists(holdAnim)) animToPlay = holdAnim;
					if(char.getAnimationName() == holdAnim || char.getAnimationName() == holdAnim + '-loop') canPlay = false;
				}

				if (ClientPrefs.data.animationCallCount != 0 && canPlay) {
					var lane:Int = note.noteData + (note.mustPress ? 4 : 0);
					if (ClientPrefs.data.animationCallCount != -1) {
						if (animationMoment[lane] >= animationCallCount) canPlay = false;
						else animationMoment[lane]++;
					}
				}

				if(canPlay) char.playAnim(animToPlay, true);
				char.holdTimer = 0;

				if(note.noteType == 'Hey!')
				{
					if(char.hasAnimation('hey'))
					{
						char.playAnim('hey', true);
						char.specialAnim = true;
						char.heyTimer = 0.6;
					}
				}
			}
		}

		if (cpuControlled && !note.isSustainNote) opponentNotes++;

		if(opponentVocals.length <= 0) vocals.volume = 1;
		strumPlayAnim(true, Std.int(Math.abs(note.noteData)));
		note.hitByOpponent = true;

		stagesFunc(function(stage:BaseStage) stage.opponentNoteHit(note));
		var result:Dynamic = callOnLuas('opponentNoteHit', [notes.members.indexOf(note), Math.abs(note.noteData), note.noteType, note.isSustainNote]);
		if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) callOnHScript('opponentNoteHit', [note]);

		if (!note.isSustainNote) invalidateNote(note);
		if (healthDrain)
		{
			if (health > maxDrain)
			{
				var drainHealth:Bool = true; // prevent health drain, *if* sustains are treated as a singular note
				if (guitarHeroSustains && note.isSustainNote) drainHealth = false;
				if (drainHealth) {
					health -= drain * drainMultiplier;
				}
			}

			if (maxDrain < 0.023) maxDrain = 0.023;
			else if (maxDrain > 0.5) maxDrain = 0.5;

			if (drain < 0.0001) drain = 0.0001;
			else if (drain > 1) drain = 1;
		}
		updateScoreText();
	}

	public function goodNoteHit(note:Note):Void
	{
		if(note.wasGoodHit) return;
		if(cpuControlled && note.ignoreNote) return;

		var isSus:Bool = note.isSustainNote; //GET OUT OF MY HEAD, GET OUT OF MY HEAD, GET OUT OF MY HEAD
		var leData:Int = Math.round(Math.abs(note.noteData));
		var leType:String = note.noteType;

		var result:Dynamic = callOnLuas('goodNoteHitPre', [notes.members.indexOf(note), leData, leType, isSus]);
		if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) result = callOnHScript('goodNoteHitPre', [note]);

		if(result == LuaUtils.Function_Stop) return;

		note.wasGoodHit = true;

		if (note.hitsoundVolume > 0 && !note.hitsoundDisabled)
			FlxG.sound.play(Paths.sound(note.hitsound), note.hitsoundVolume);

		if(!note.hitCausesMiss) //Common notes
		{
			if(!note.noAnimation)
			{
				var animToPlay:String = singAnimations[Std.int(Math.abs(Math.min(singAnimations.length-1, note.noteData)))] + note.animSuffix;

				var char:Character = boyfriend;
				var animCheck:String = 'hey';
				if(note.gfNote)
				{
					char = gf;
					animCheck = 'cheer';
				}

				if(char != null)
				{
					var canPlay:Bool = true;
					if(note.isSustainNote)
					{
						var holdAnim:String = animToPlay + '-hold';
						if(char.animation.exists(holdAnim)) animToPlay = holdAnim;
						if(char.getAnimationName() == holdAnim || char.getAnimationName() == holdAnim + '-loop') canPlay = false;
					}

					if (ClientPrefs.data.animationCallCount != 0 && canPlay) {
						var lane:Int = note.noteData + (note.mustPress ? 4 : 0);
						if (ClientPrefs.data.animationCallCount != -1) {
							if (animationMoment[lane] >= animationCallCount) canPlay = false;
							else animationMoment[lane]++;
						}
					}

					if(canPlay) char.playAnim(animToPlay, true);
					char.holdTimer = 0;

					if(note.noteType == 'Hey!')
					{
						if(char.hasAnimation(animCheck))
						{
							char.playAnim(animCheck, true);
							char.specialAnim = true;
							char.heyTimer = 0.6;
						}
					}
				}
			}

			if(!cpuControlled)
			{
				var spr = playerStrums.members[note.noteData];
				if(spr != null) spr.playAnim('confirm', true);
			}
			else strumPlayAnim(false, Std.int(Math.abs(note.noteData)));
			vocals.volume = 1;

			if (!note.isSustainNote)
			{
				combo++;
				popUpScore(note);
			}
			var gainHealth:Bool = true; // prevent health gain, *if* sustains are treated as a singular note
			if (guitarHeroSustains && note.isSustainNote) gainHealth = false;
			if (gainHealth) {
				health += hitHealth * healthGain;
			}
			updateScoreText();
		}
		else //Notes that count as a miss if you hit them (Hurt notes for example)
		{
			if(!note.noMissAnimation)
			{
				switch(note.noteType)
				{
					case 'Hurt Note':
						if(boyfriend.hasAnimation('hurt'))
						{
							boyfriend.playAnim('hurt', true);
							boyfriend.specialAnim = true;
						}
				}
			}

			noteMiss(note);
			if(!note.noteSplashData.disabled && !note.isSustainNote) spawnNoteSplashOnNote(note);
		}

		if (cpuControlled && !note.isSustainNote) playerNotes++;

		stagesFunc(function(stage:BaseStage) stage.goodNoteHit(note));
		var result:Dynamic = callOnLuas('goodNoteHit', [notes.members.indexOf(note), leData, leType, isSus]);
		if(result != LuaUtils.Function_Stop && result != LuaUtils.Function_StopHScript && result != LuaUtils.Function_StopAll) callOnHScript('goodNoteHit', [note]);
		if(!note.isSustainNote) invalidateNote(note);
	}

	public function invalidateNote(note:Note):Void {
		note.kill();
		notes.remove(note, true);
		if (betterRecycle) {
			notes.push(note);
		} else {
			note.destroy();
		}
	}

	public function spawnNoteSplashOnNote(note:Note) {
		if(note != null) {
			var strum:StrumNote = playerStrums.members[note.noteData];
			if(strum != null) {
				if (ClientPrefs.data.splashCount == 0) return;
				if (ClientPrefs.data.splashCount != -1) {
					var lane:Int = note.noteData + (note.mustPress ? 4 : 0);
					if (splashMoment[lane] >= splashCount) return;
					if (splashUsing[lane] != null && splashUsing[lane].length >= splashCount) return;
					splashMoment[lane]++;
				}
				spawnNoteSplash(strum.x, strum.y, note.noteData, note, strum);
			}
		}
	}

	public function spawnNoteSplash(x:Float = 0, y:Float = 0, ?data:Int = 0, ?note:Note, ?strum:StrumNote) {
		var splash:NoteSplash = grpNoteSplashes.recycle(NoteSplash);
		splash.babyArrow = strum;
		splash.spawnSplashNote(x, y, data, note);
		grpNoteSplashes.add(splash);
	}

	override function destroy() {
		if (psychlua.CustomSubstate.instance != null)
		{
			closeSubState();
			resetSubState();
		}

		#if ZS_ALLOWED
		cleanupTranspiledFiles();
		#end

		#if LUA_ALLOWED
		for (lua in luaArray)
		{
			lua.call('onDestroy', []);
			lua.stop();
		}
		luaArray = null;
		FunkinLua.customFunctions.clear();
		#end

		#if HSCRIPT_ALLOWED
		for (script in hscriptArray)
			if(script != null)
			{
				if(script.exists('onDestroy')) script.call('onDestroy');
				script.destroy();
			}

		hscriptArray = null;
		#end
		stagesFunc(function(stage:BaseStage) stage.destroy());

		#if VIDEOS_ALLOWED
		if(videoCutscene != null)
		{
			videoCutscene.destroy();
			videoCutscene = null;
		}
		#end

		FlxG.stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyPress);
		FlxG.stage.removeEventListener(KeyboardEvent.KEY_UP, onKeyRelease);

		FlxG.camera.setFilters([]);

		#if FLX_PITCH FlxG.sound.music.pitch = 1; #end
		FlxG.animationTimeScale = 1;

		Note.globalRgbShaders = [];
		backend.NoteTypesConfig.clearNoteTypesData();

		NoteSplash.configs.clear();
		instance = null;
		inPlayState = false;
		super.destroy();
	}

	var lastStepHit:Int = -1;
	override function stepHit()
	{
		super.stepHit();

		if(curStep == lastStepHit) {
			return;
		}

		lastStepHit = curStep;
		setOnScripts('curStep', curStep);
		callOnScripts('onStepHit');
	}

	var lastBeatHit:Int = -1;

	override function beatHit()
	{
		if(lastBeatHit >= curBeat) {
			//trace('BEAT HIT: ' + curBeat + ', LAST HIT: ' + lastBeatHit);
			return;
		}

		if (camZooming && FlxG.camera.zoom < 1.35 && usingBopIntervalEvent && ClientPrefs.data.camZooms && (curBeat % camZoomingInterval == 0))
		{
			FlxG.camera.zoom += 0.015 * camZoomingMult;
			camHUD.zoom += 0.03 * camZoomingMult;
		}

		if (generatedMusic)
			notes.sort(FlxSort.byY, ClientPrefs.data.downScroll ? FlxSort.ASCENDING : FlxSort.DESCENDING);

		iconP1.scale.set(1.2, 1.2);
		iconP2.scale.set(1.2, 1.2);

		iconP1.updateHitbox();
		iconP2.updateHitbox();

		characterBopper(curBeat);

		super.beatHit();
		lastBeatHit = curBeat;

		setOnScripts('curBeat', curBeat);
		callOnScripts('onBeatHit');
	}

	public function characterBopper(beat:Int):Void
	{
		if (gf != null && beat % Math.round(gfSpeed * gf.danceEveryNumBeats) == 0 && !gf.getAnimationName().startsWith('sing') && !gf.stunned)
			gf.dance();
		if (boyfriend != null && beat % boyfriend.danceEveryNumBeats == 0 && !boyfriend.getAnimationName().startsWith('sing') && !boyfriend.stunned)
			boyfriend.dance();
		if (dad != null && beat % dad.danceEveryNumBeats == 0 && !dad.getAnimationName().startsWith('sing') && !dad.stunned)
			dad.dance();
	}

	public function playerDance():Void
	{
		var anim:String = boyfriend.getAnimationName();
		if(boyfriend.holdTimer > Conductor.stepCrochet * (0.0011 #if FLX_PITCH / FlxG.sound.music.pitch #end) * boyfriend.singDuration && anim.startsWith('sing') && !anim.endsWith('miss'))
			boyfriend.dance();
	}

	override function sectionHit()
	{
		if (SONG.notes[curSection] != null)
		{
			if (generatedMusic && !endingSong && !isCameraOnForcedPos)
				moveCameraSection();

			if (camZooming && FlxG.camera.zoom < 1.35 && !usingBopIntervalEvent && ClientPrefs.data.camZooms)
			{
				FlxG.camera.zoom += 0.015 * camZoomingMult;
				camHUD.zoom += 0.03 * camZoomingMult;
			}

			if (SONG.notes[curSection].changeBPM)
			{
				Conductor.bpm = SONG.notes[curSection].bpm;
				setOnScripts('curBpm', Conductor.bpm);
				setOnScripts('crochet', Conductor.crochet);
				setOnScripts('stepCrochet', Conductor.stepCrochet);
			}
			setOnScripts('mustHitSection', SONG.notes[curSection].mustHitSection);
			setOnScripts('altAnim', SONG.notes[curSection].altAnim);
			setOnScripts('gfSection', SONG.notes[curSection].gfSection);
		}
		super.sectionHit();

		setOnScripts('curSection', curSection);
		callOnScripts('onSectionHit');
	}

	#if LUA_ALLOWED
	public function startLuasNamed(luaFile:String)
	{
		#if MODS_ALLOWED
		var luaToLoad:String = Paths.modFolders(luaFile);
		if(!FileSystem.exists(luaToLoad))
			luaToLoad = Paths.getSharedPath(luaFile);

		if(FileSystem.exists(luaToLoad))
		#elseif sys
		var luaToLoad:String = Paths.getSharedPath(luaFile);
		if(OpenFlAssets.exists(luaToLoad))
		#end
		{
			if (luaDebugger) LuaDebugger.logLua(luaToLoad, 'Loading script', "INFO");
			for (script in luaArray)
				if(script.scriptName == luaToLoad) return false;

			var luaScript = new FunkinLua(luaToLoad);
			if (luaDebugger) LuaDebugger.enableDebugMode(luaScript);
			return true;
		}
		return false;
	}
	#end

	#if HSCRIPT_ALLOWED
	public function startHScriptsNamed(scriptFile:String)
	{
		#if MODS_ALLOWED
		var scriptToLoad:String = Paths.modFolders(scriptFile);
		if(!FileSystem.exists(scriptToLoad))
			scriptToLoad = Paths.getSharedPath(scriptFile);
		#else
		var scriptToLoad:String = Paths.getSharedPath(scriptFile);
		#end

		if(FileSystem.exists(scriptToLoad))
		{
			if (haxeDebugger) HaxeDebugger.logScript(scriptToLoad, 'Loading script', "INFO");
			if (Iris.instances.exists(scriptToLoad)) return false;

			var hscript = initHScript(scriptToLoad);
			if (haxeDebugger) HaxeDebugger.enableTraceCapture(hscript, scriptToLoad);
			return true;
		}
		return false;
	}

	public function initHScript(file:String):HScript
	{
		if (haxeDebugger) HaxeDebugger.logScript(file, 'Initializing HScript', "INFO");
		var newScript:HScript = null;
		try
		{
			newScript = new HScript(null, file);
			if (newScript.exists('onCreate')) {
				HaxeDebugger.logScript(file, 'Calling onCreate', "INFO");
				newScript.call('onCreate');
			}
			if (haxeDebugger) HaxeDebugger.logScript(file, 'Initialized successfully', "SUCCESS");
			trace('initialized hscript interp successfully: $file');
			hscriptArray.push(newScript);
			return newScript;
		}
		catch(e:IrisError)
		{
			if (haxeDebugger) HaxeDebugger.logScript(file, 'Error: ' + e, "ERROR");
			var pos:HScriptInfos = cast {fileName: file, showLine: false};
			Iris.error(Printer.errorToString(e, false), pos);
			var newScript:HScript = cast (Iris.instances.get(file), HScript);
			if(newScript != null)
				newScript.destroy();
			return null;
		}
	}
	#end

    #if ZS_ALLOWED
    public function startZSScriptsNamed(zsFile:String) {
        #if MODS_ALLOWED
        var zsToLoad:String = Paths.modFolders(zsFile);
        if(!FileSystem.exists(zsToLoad))
            zsToLoad = Paths.getSharedPath(zsFile);

        if(FileSystem.exists(zsToLoad))
        #elseif sys
        var zsToLoad:String = Paths.getSharedPath(zsFile);
        if(OpenFlAssets.exists(zsToLoad))
        #end
        {
            loadZSEvent(zsToLoad);
            return true;
        }
        return false;
    }
    #end

	public function callOnScripts(funcToCall:String, args:Array<Dynamic> = null, ignoreStops = false, exclusions:Array<String> = null, excludeValues:Array<Dynamic> = null):Dynamic {
		var returnVal:Dynamic = LuaUtils.Function_Continue;
		if(args == null) args = [];
		if(exclusions == null) exclusions = [];
		if(excludeValues == null) excludeValues = [LuaUtils.Function_Continue];

		var result:Dynamic = callOnLuas(funcToCall, args, ignoreStops, exclusions, excludeValues);
		if(result == null || excludeValues.contains(result)) result = callOnHScript(funcToCall, args, ignoreStops, exclusions, excludeValues);
		return result;
	}

	public function callOnLuas(funcToCall:String, args:Array<Dynamic> = null, ignoreStops = false, exclusions:Array<String> = null, excludeValues:Array<Dynamic> = null):Dynamic {
		var returnVal:Dynamic = LuaUtils.Function_Continue;
		#if LUA_ALLOWED
		if(args == null) args = [];
		if(exclusions == null) exclusions = [];
		if(excludeValues == null) excludeValues = [LuaUtils.Function_Continue];

		var arr:Array<FunkinLua> = [];
		for (script in luaArray)
		{
			if(script.closed)
			{
				arr.push(script);
				continue;
			}

			if(exclusions.contains(script.scriptName))
				continue;

			try {
				var myValue:Dynamic = script.call(funcToCall, args);
				if((myValue == LuaUtils.Function_StopLua || myValue == LuaUtils.Function_StopAll) && !excludeValues.contains(myValue) && !ignoreStops)
				{
					returnVal = myValue;
					break;
				}

				if(myValue != null && !excludeValues.contains(myValue))
					returnVal = myValue;
			} catch (e:Dynamic) {
				if (luaDebugger) LuaDebugger.log('ERROR in Lua script ${script.scriptName} calling $funcToCall: $e', "ERROR");
				if (haxeDebugger) HaxeDebugger.log('ERROR in Lua script ${script.scriptName} calling $funcToCall: $e', "ERROR");
			}

			if(script.closed) arr.push(script);
		}

		if(arr.length > 0)
			for (script in arr)
				luaArray.remove(script);
		#end
		return returnVal;
	}

	public function callOnHScript(funcToCall:String, args:Array<Dynamic> = null, ?ignoreStops:Bool = false, exclusions:Array<String> = null, excludeValues:Array<Dynamic> = null):Dynamic {
		var returnVal:Dynamic = LuaUtils.Function_Continue;

		#if HSCRIPT_ALLOWED
		if(exclusions == null) exclusions = new Array();
		if(excludeValues == null) excludeValues = new Array();
		excludeValues.push(LuaUtils.Function_Continue);

		var len:Int = hscriptArray.length;
		if (len < 1)
			return returnVal;

		for(script in hscriptArray)
		{
			@:privateAccess
			if(script == null || !script.exists(funcToCall) || exclusions.contains(script.origin))
				continue;

			try {
				var callValue = script.call(funcToCall, args);
				if(callValue != null)
				{
					var myValue:Dynamic = callValue.returnValue;

					if((myValue == LuaUtils.Function_StopHScript || myValue == LuaUtils.Function_StopAll) && !excludeValues.contains(myValue) && !ignoreStops)
					{
						returnVal = myValue;
						break;
					}

					if(myValue != null && !excludeValues.contains(myValue))
						returnVal = myValue;
				}
			} catch(e:Dynamic) {
				if (luaDebugger) LuaDebugger.log('ERROR in HScript ${script.origin} calling $funcToCall: $e', "ERROR");
				if (haxeDebugger) HaxeDebugger.log('ERROR in HScript ${script.origin} calling $funcToCall: $e', "ERROR");
			}
		}
		#end

		return returnVal;
	}

	public function setOnScripts(variable:String, arg:Dynamic, exclusions:Array<String> = null) {
		if(exclusions == null) exclusions = [];
		setOnLuas(variable, arg, exclusions);
		setOnHScript(variable, arg, exclusions);
	}

	public function setOnLuas(variable:String, arg:Dynamic, exclusions:Array<String> = null) {
		#if LUA_ALLOWED
		if(exclusions == null) exclusions = [];
		for (script in luaArray) {
			if(exclusions.contains(script.scriptName))
				continue;

			script.set(variable, arg);
		}
		#end
	}

	public function setOnHScript(variable:String, arg:Dynamic, exclusions:Array<String> = null) {
		#if HSCRIPT_ALLOWED
		if(exclusions == null) exclusions = [];
		for (script in hscriptArray) {
			if(exclusions.contains(script.origin))
				continue;

			script.set(variable, arg);
		}
		#end
	}

	function strumPlayAnim(isDad:Bool, id:Int) {
		var spr:StrumNote = null;
		if(isDad) {
			spr = opponentStrums.members[id];
		} else {
			spr = playerStrums.members[id];
		}

		if(spr != null) {
			spr.playAnim('confirm', true);
			var strumCurAnim = spr.animation.curAnim;
			spr.resetAnim = (ClientPrefs.data.strumLitStyle == 'BPM Based') ? (Conductor.stepCrochet * 1.5 / 1000) / playbackRate : (1 / strumCurAnim.frameRate) * strumCurAnim.numFrames;
		}

		var strumHitId = id + (isDad ? 0 : 4);
		if (!toBool(hit & 1 << strumHitId)) {
			hit |= 1 << strumHitId;
		}
	}

	#if ZS_ALLOWED
	function loadZSScript(path:String) {
		try {
			var zsContent = File.getContent(path);

			trace('Loading ZS script: $path');
    		if (zsDebugger) ZSDebugger.log('Loading ZS script: $path');

			var luaContent = ZSTranspiler.transpile(zsContent);

			if (luaContent != null) {
				if (zsDebugger) {
					var debugPath = path.replace(".zs", "_debug.lua");
					File.saveContent(debugPath, luaContent);
				}

				var tempDir = Sys.getEnv("TEMP");
				#if windows
				if (tempDir == null) tempDir = "C:\\Windows\\Temp\\";
				#else
				if (tempDir == null) tempDir = "/tmp/";
				#end

				var tempFile = tempDir + "_zs_" + Math.floor(Math.random() * 1000000) + ".lua";
				File.saveContent(tempFile, luaContent);

				var luaScript = new FunkinLua(tempFile);
				instance.luaArray.push(luaScript);

				FileSystem.deleteFile(tempFile);
				if (zsDebugger) ZSDebugger.log('ZS script loaded: $path');
			} else {
				for (err in ZSTranspiler.errors) {
					trace('ZS Error in $path: $err');
					if (zsDebugger) ZSDebugger.logError('ZS Error in $path: $err');
				}
			}
		} catch(e:Dynamic) {
			trace('Failed to load ZS script $path: $e');
			if (zsDebugger) ZSDebugger.logError('Failed to load ZS script $path: $e');
		}
	}

	function cleanupTranspiledFiles() {
		#if ZS_ALLOWED
		for (script in luaArray) {
			var path = script.scriptName;
			if (path.indexOf("-transpiled.lua") > -1) {
				var luaPath = path;
				var zsPath = path.replace("-transpiled.lua", ".zs");

				if (FileSystem.exists(luaPath)) {
					FileSystem.deleteFile(luaPath);
				}

				#if windows
				Sys.command('attrib -H "' + zsPath + '"');
				#elseif linux
				var hiddenPath = zsPath.replace(".zs", ".zs.hidden");
				if (FileSystem.exists(hiddenPath)) {
					FileSystem.rename(hiddenPath, zsPath);
				}
				#elseif mac
				Sys.command('chflags nohidden "' + zsPath + '"');
				#end
			}
		}
		#end
	}

	function loadZSEvent(path:String) {
		try {
			var zsContent = File.getContent(path);
			var luaContent = ZSTranspiler.transpile(zsContent);

			if (luaContent != null) {
				var luaPath = path.replace(".zs", "-transpiled.lua");

				trace('Loading ZS event script: $path');
				if (zsDebugger) ZSDebugger.log('Loading ZS event script: $path');
				trace('Transpiled Lua saved to: $luaPath');
				if (zsDebugger) ZSDebugger.log('Transpiled Lua saved to: $luaPath');

				File.saveContent(luaPath, luaContent);

				#if windows
				Sys.command('attrib +H "' + path + '"');
				#elseif linux
				var hiddenPath = path.replace(".zs", ".zs.hidden");
				FileSystem.rename(path, hiddenPath);
				#elseif mac
				Sys.command('chflags hidden "' + path + '"');
				#end

				var luaScript = new FunkinLua(luaPath);
				PlayState.instance.luaArray.push(luaScript);
				if (zsDebugger) ZSDebugger.log('ZS event script loaded: $path');
			} else {
				for (err in ZSTranspiler.errors) {
					trace('ZS Error in $path: $err');
					if (zsDebugger) ZSDebugger.logError('ZS Error in $path: $err');
				}
			}
		} catch(e:Dynamic) {
			trace('Failed to load ZS event script $path: $e');
			if (zsDebugger) ZSDebugger.logError('Failed to load ZS script $path: $e');
		}
	}
	#end

	public var ratingName:String = '?';
	public var ratingPercent:Float;
	public var ratingFC:String;
	public function RecalculateRating(badHit:Bool = false, scoreBop:Bool = true) {
		setOnScripts('score', songScore);
		setOnScripts('misses', songMisses);
		setOnScripts('hits', songHits);
		setOnScripts('combo', combo);

		var ret:Dynamic = callOnScripts('onRecalculateRating', null, true);
		if(ret != LuaUtils.Function_Stop)
		{
			ratingName = '?';
			if(totalPlayed != 0) //Prevent divide by 0
			{
				// Rating Percent
				ratingPercent = Math.min(1, Math.max(0, totalNotesHit / totalPlayed));
				//trace((totalNotesHit / totalPlayed) + ', Total: ' + totalPlayed + ', notes hit: ' + totalNotesHit);

				// Rating Name
				ratingName = ratingStuff[ratingStuff.length-1][0]; //Uses last string
				if(ratingPercent < 1)
					for (i in 0...ratingStuff.length-1)
						if(ratingPercent < ratingStuff[i][1])
						{
							ratingName = ratingStuff[i][0];
							break;
						}
			}
			fullComboFunction();
		}
		setOnScripts('rating', ratingPercent);
		setOnScripts('ratingName', ratingName);
		setOnScripts('ratingFC', ratingFC);
		setOnScripts('totalPlayed', totalPlayed);
		setOnScripts('totalNotesHit', totalNotesHit);
		updateScore(badHit, scoreBop); // score will only update after rating is calculated, if it's a badHit, it shouldn't bounce
	}

	#if ACHIEVEMENTS_ALLOWED
	private function checkForAchievement(achievesToCheck:Array<String> = null)
	{
		if(chartingMode) return;

		var usedPractice:Bool = (ClientPrefs.getGameplaySetting('practice') || ClientPrefs.getGameplaySetting('botplay'));
		if(cpuControlled) return;

		for (name in achievesToCheck) {
			if(!Achievements.exists(name)) continue;

			var unlock:Bool = false;
			if (name != WeekData.getWeekFileName() + '_nomiss') // common achievements
			{
				switch(name)
				{
					case 'ur_bad':
						unlock = (ratingPercent < 0.2 && !practiceMode);

					case 'ur_good':
						unlock = (ratingPercent >= 1 && !usedPractice);

					case 'oversinging':
						unlock = (boyfriend.holdTimer >= 10 && !usedPractice);

					case 'hype':
						unlock = (!boyfriendIdled && !usedPractice);

					case 'two_keys':
						unlock = (!usedPractice && keysPressed.length <= 2);

					case 'toastie':
						unlock = (!ClientPrefs.data.cacheOnGPU && !ClientPrefs.data.shaders && ClientPrefs.data.lowQuality && !ClientPrefs.data.antialiasing);

					#if BASE_GAME_FILES
					case 'debugger':
						unlock = (songName == 'test' && !usedPractice);
					#end
				}
			}
			else // any FC achievements, name should be "weekFileName_nomiss", e.g: "week3_nomiss";
			{
				if(isStoryMode && campaignMisses + songMisses < 1 && Difficulty.getString().toUpperCase() == 'HARD'
					&& storyPlaylist.length <= 1 && !changedDifficulty && !usedPractice)
					unlock = true;
			}

			if(unlock) Achievements.unlock(name);
		}
	}
	#end

	#if (!flash && sys)
	public var runtimeShaders:Map<String, Array<String>> = new Map<String, Array<String>>();
	#end
	public function createRuntimeShader(shaderName:String):ErrorHandledRuntimeShader
	{
		#if (!flash && sys)
		if(!ClientPrefs.data.shaders) return new ErrorHandledRuntimeShader(shaderName);

		if(!runtimeShaders.exists(shaderName) && !initLuaShader(shaderName))
		{
			FlxG.log.warn('Shader $shaderName is missing!');
			return new ErrorHandledRuntimeShader(shaderName);
		}

		var arr:Array<String> = runtimeShaders.get(shaderName);
		return new ErrorHandledRuntimeShader(shaderName, arr[0], arr[1]);
		#else
		FlxG.log.warn("Platform unsupported for Runtime Shaders!");
		return null;
		#end
	}

	public function initLuaShader(name:String, ?glslVersion:Int = 120)
	{
		if(!ClientPrefs.data.shaders) return false;

		#if (!flash && sys)
		if(runtimeShaders.exists(name))
		{
			FlxG.log.warn('Shader $name was already initialized!');
			return true;
		}

		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), 'shaders/'))
		{
			var frag:String = folder + name + '.frag';
			var vert:String = folder + name + '.vert';
			var found:Bool = false;
			if(FileSystem.exists(frag))
			{
				frag = File.getContent(frag);
				found = true;
			}
			else frag = null;

			if(FileSystem.exists(vert))
			{
				vert = File.getContent(vert);
				found = true;
			}
			else vert = null;

			if(found)
			{
				runtimeShaders.set(name, [frag, vert]);
				//trace('Found shader $name!');
				return true;
			}
		}
			#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
			addTextToDebug('Missing shader $name .frag AND .vert files!', FlxColor.RED);
			#else
			FlxG.log.warn('Missing shader $name .frag AND .vert files!');
			#end
		#else
		FlxG.log.warn('This platform doesn\'t support Runtime Shaders!');
		#end
		return false;
	}

	public function tableContains(table:Dynamic, value:Dynamic):Bool {
		if (table == null) return false;

		// Handle infinite set names (ASCII, transpiled from unicode)
		if (Std.is(table, String)) {
			var setName:String = cast table;
			var bits = getSystemBitSize();
			return switch(setName) {
				case "natural": zsNaturalInRange(Std.int(value), bits);
				case "naturalStar": zsNaturalStarInRange(Std.int(value), bits);
				case "integer": zsIntegerInRange(Std.int(value), bits);
				case "rational": zsRationalInRange(value, bits);
				case "algebraic": zsAlgebraicInRange(value, bits);
				case "real": zsRealInRange(value, bits);
				case "complex": zsComplexInRange(value, 0, bits);
				case "prime": zsPrimeInRange(Std.int(value), bits);
				case "irrational": zsIrrationalInRange(value, bits);
				case "imaginary": zsImaginaryInRange(value, 0, bits);
				default: false;
			}
		}

		if (Std.is(table, Array)) {
			var arr:Array<Dynamic> = cast table;
			for (v in arr) {
				if (v == value) return true;
			}
		}
		return false;
	}

	public function notTableContains(table:Dynamic, value:Dynamic):Bool {
		return !tableContains(table, value);
	}

	public function tableIntersection(A:Dynamic, B:Dynamic):Array<Dynamic> {
		var result:Array<Dynamic> = [];
		if (A == null || B == null) return result;
		if (Std.is(A, Array) && Std.is(B, Array)) {
			var arrA:Array<Dynamic> = cast A;
			var arrB:Array<Dynamic> = cast B;
			for (v in arrA) {
				if (tableContains(arrB, v)) {
					result.push(v);
				}
			}
		}
		return result;
	}

	public function tableUnion(A:Dynamic, B:Dynamic):Array<Dynamic> {
		var result:Array<Dynamic> = [];
		if (A != null && Std.is(A, Array)) {
			var arrA:Array<Dynamic> = cast A;
			for (v in arrA) {
				if (notTableContains(result, v)) {
					result.push(v);
				}
			}
		}
		if (B != null && Std.is(B, Array)) {
			var arrB:Array<Dynamic> = cast B;
			for (v in arrB) {
				if (notTableContains(result, v)) {
					result.push(v);
				}
			}
		}
		return result;
	}

	public function tableComplement(A:Dynamic, B:Dynamic):Array<Dynamic> {
		var result:Array<Dynamic> = [];
		if (B == null) return result;
		if (Std.is(B, Array)) {
			var arrB:Array<Dynamic> = cast B;
			if (A == null || !Std.is(A, Array)) {
				for (v in arrB) {
					result.push(v);
				}
				return result;
			}
			var arrA:Array<Dynamic> = cast A;
			for (v in arrB) {
				if (notTableContains(arrA, v)) {
					result.push(v);
				}
			}
		}
		return result;
	}

	public function tableDifference(A:Dynamic, B:Dynamic):Array<Dynamic> {
		var result:Array<Dynamic> = [];
		if (A == null) return result;
		if (Std.is(A, Array) && Std.is(B, Array)) {
			var arrA:Array<Dynamic> = cast A;
			var arrB:Array<Dynamic> = cast B;
			for (v in arrA) {
				if (notTableContains(arrB, v)) {
					result.push(v);
				}
			}
		}
		return result;
	}

	public function subsetEq(A:Dynamic, B:Dynamic):Bool {
		if (A == null) return true;
		if (!Std.is(A, Array)) return false;
		var arrA:Array<Dynamic> = cast A;
		if (arrA.length == 0) return true;
		if (!Std.is(B, Array)) return false;
		var arrB:Array<Dynamic> = cast B;
		for (v in arrA) {
			if (notTableContains(arrB, v)) {
				return false;
			}
		}
		return true;
	}

	public function subsetStrict(A:Dynamic, B:Dynamic):Bool {
		if (!Std.is(A, Array) || !Std.is(B, Array)) return false;
		var arrA:Array<Dynamic> = cast A;
		var arrB:Array<Dynamic> = cast B;
		return subsetEq(A, B) && arrA.length < arrB.length;
	}

	public function supersetEq(A:Dynamic, B:Dynamic):Bool {
		return subsetEq(B, A);
	}

	public function supersetStrict(A:Dynamic, B:Dynamic):Bool {
		if (!Std.is(A, Array) || !Std.is(B, Array)) return false;
		var arrA:Array<Dynamic> = cast A;
		var arrB:Array<Dynamic> = cast B;
		return supersetEq(A, B) && arrA.length > arrB.length;
	}

	public function notSubsetEq(A:Dynamic, B:Dynamic):Bool {
		return !subsetEq(A, B);
	}

	public function notSupersetEq(A:Dynamic, B:Dynamic):Bool {
		return !supersetEq(A, B);
	}

	public function forAll(collection:Dynamic, condition:Dynamic):Bool {
		if (collection == null) return true;
		if (!Std.is(collection, Array)) return true;

		var arr:Array<Dynamic> = cast collection;
		for (v in arr) {
			if (Reflect.isFunction(condition)) {
				var func:Dynamic = cast condition;
				if (!func(v)) return false;
			} else {
				if (v != condition) return false;
			}
		}
		return true;
	}

	public function existsIn(collection:Dynamic, condition:Dynamic):Bool {
		if (collection == null) return false;
		if (!Std.is(collection, Array)) return false;

		var arr:Array<Dynamic> = cast collection;
		for (v in arr) {
			if (Reflect.isFunction(condition)) {
				var func:Dynamic = cast condition;
				if (func(v)) return true;
			} else {
				if (v == condition) return true;
			}
		}
		return false;
	}

	inline function initSpawnInfo(casted:CastNote) {
		noteDataInfo = casted.noteData;
		castHold = toBool(noteDataInfo & (1<<9));
		castMust = toBool(noteDataInfo & (1<<8));
		availNoteData = (noteDataInfo + (castMust ? 4 : 0)) & 255;
		prevSus[availNoteData] = currSus[availNoteData];
		currSus[availNoteData] = castHold;

		shownTime = showNotes ? castHold ? Math.max(spawnTime / songSpeed, Conductor.stepCrochet) : spawnTime / songSpeed : 0;
		shownRealTime = shownTime * 0.001;
	}

	inline function applySkipRange(from:Int, to:Int) {
		skipNoteFrom = unspawnNotes[from];
		skipNoteData = 0;

		while (from < to) {
			skipNoteFrom = unspawnNotes[from];

			if (skipNoteFrom.cmpSpam != null) {
				spamNotes.push({
					remaining: (skipNoteFrom.cmpSpam[0]),
					density: skipNoteFrom.cmpSpam[1],
					seedNote: skipNoteFrom
				});

				skipNoteFrom.cmpSpam = null;
				continue;
			}
			skipNoteData = skipNoteFrom.noteData;

			rangeCastHold = (skipNoteData & (1 << 9)) != 0;
			rangeCastMust = (skipNoteData & (1 << 8)) != 0;
			rangeLane = (skipNoteData + (rangeCastMust ? 4 : 0)) & 255;

			skipHit |= 1 << rangeLane;

			if (cpuControlled) {
				if (!rangeCastHold)
					rangeCastMust ? skipBf += skipNoteFrom.density ?? 1 : skipOp += skipNoteFrom.density ?? 1;
			} else {
				rangeCastMust ? noteMissPress(rangeLane) : skipOp += skipNoteFrom.density ?? 1;
			}

			if (rangeCastMust) skipBfCNote = skipNoteFrom; else skipOpCNote = skipNoteFrom;
			++from;
		}
	}

	inline function findSkipBoundary(start:Int, fp:Float):Int {
		firstId = start;
		lastId = unspawnNotes.length;

		while (firstId < lastId) {
			middleId = (firstId + lastId) >>> 1;
			middleNote = unspawnNotes[middleId];

			if (fp > middleNote.strumTime)
				firstId = middleId + 1;
			else
				lastId = middleId;
		}

		return firstId;
	}

	inline function fastSkipRegularNotes(fp:Float):Bool {
		if ((!optimizeSpawnNote && !skipSpawnNote) || !bulkSkip)
			return false;

		lastId = findSkipBoundary(currentId, fp);

		if (lastId > currentId) {
			applySkipRange(currentId, lastId);
			currentId = lastId;
			return true;
		}

		return false;
	}

	function spamSpawn() {
		for (spam in spamNotes) {
			fixedPosition = Conductor.songPosition - ClientPrefs.data.noteOffset;
			limitCount = notes.countLiving();

			initSpawnInfo(spam.seedNote);
			isDisplay = spam.seedNote.strumTime - fixedPosition < shownTime;

			while (isDisplay && limitCount < limitNotes)
			{
				prevStrumTime = spam.seedNote.strumTime;
				canBeHit = fixedPosition > spam.seedNote.strumTime;
				timeLimit = (nanoPosition ? CoolUtil.getNanoTime() : Timer.stamp()) - timeout < shownRealTime;

				isCanPass = !skipSpawnNote || (keepNotes ? !canBeHit : timeLimit);
				if (showAfter) {
					if (!showAgain && !canBeHit) {
						showAgain = true;
						lDist = []; dist = [];
						lDist.resize(8); dist.resize(8);
						timeout = nanoPosition ? CoolUtil.getNanoTime() : Timer.stamp();
					}
				}
				if ((!canBeHit || !optimizeSpawnNote) && isCanPass) {
					spawn(spam.seedNote);
				} else {
					bulkSkipCount = 0;
					noteInterval = (15000 / spawnBPM) / spam.density;
					if (spam.seedNote.strumTime < fixedPosition) {
						bulkSkipCount = Math.ffloor((fixedPosition - spam.seedNote.strumTime) / noteInterval) - 1;
						bulkSkipCount = Math.min(bulkSkipCount, spam.remaining);
					}
					if (bulkSkipCount > 0) {
						spam.seedNote.strumTime += bulkSkipCount * noteInterval;
						spam.remaining -= bulkSkipCount;
						if (castMust) skipBf += bulkSkipCount;
						else skipOp += bulkSkipCount;
						skipCnt += bulkSkipCount;
						if (castMust) skipBfCNote = spam.seedNote; else skipOpCNote = spam.seedNote;

						if (spam.remaining <= 0) {
							spamNotes.remove(spam);
							break;
						}
					}
					skipNote(spam.seedNote);
				}

				if (spam.remaining > 0)
					spam.remaining--;
				else { spamNotes.remove(spam); break; }
				spam.seedNote.strumTime += (15000/spawnBPM)/spam.density;
				spawnBPM = Conductor.getBPMFromSeconds(spam.seedNote.strumTime).bpm;

				initSpawnInfo(spam.seedNote);
				isDisplay = spam.seedNote.strumTime - fixedPosition < shownTime && spam.seedNote.strumTime != prevStrumTime;
				timeLimit = (nanoPosition ? CoolUtil.getNanoTime() : Timer.stamp()) - timeout < shownRealTime;
			}
		}
	}

	function spawn(targetNote:CastNote) {
		// H-Slice betterRecycle logic
		if (betterRecycle) {
			dunceNote = notes.spawnNote(targetNote);
		} else {
			dunceNote = notes.recycle(Note).recycleNote(targetNote);
		}
		dunceNote.spawned = true;

		// H-Slice hideOverlapped visibility logic
		strumGroup = dunceNote.mustPress ? playerStrums : opponentStrums;
		dunceNote.strum = strumGroup.members[dunceNote.noteData];
		dist[availNoteData] = 0.45 * (Conductor.songPosition - dunceNote.strumTime) * songSpeed;

		if (hideOverlapped > 0) {
			iDist[availNoteData] = dist[availNoteData] - lDist[availNoteData];
			dunceNote.visible = prevSus[availNoteData] != currSus[availNoteData] || Math.abs(iDist[availNoteData]) >= hideOverlapped;
			if (dunceNote.visible) {
				lDist[availNoteData] = dist[availNoteData];
				#if !flash
				if (ClientPrefs.data.noteShaders) {
					dunceNote.rgbShader.enabled = true;
					dunceNote.defaultRGB();
					if (dunceNote.hitCausesMiss) {
						dunceNote.rgbShader.r = 0xFF101010;
						dunceNote.rgbShader.g = 0xFFFF0000;
						dunceNote.rgbShader.b = 0xFF990022;
					}
				}
				#end
			} else {
				#if !flash
				dunceNote.rgbShader.enabled = false;
				#end
			}
		} else {
			dunceNote.visible = true;
		}

		parsedNotes++;
	}

	function skipNote(targetNote:CastNote) {
		// Skip notes without spawning
		skipHit |= 1 << availNoteData;
		if (!timeLimit) ++skipTimeOut;

		if (cpuControlled) {
			if (!castHold) castMust ? skipBf += targetNote.density ?? 1 : skipOp += targetNote.density ?? 1;
		} else castMust ? noteMissPress(availNoteData) : skipOp += targetNote.density ?? 1;

		if (castMust) skipBfCNote = targetNote; else skipOpCNote = targetNote;
	}

	public function noteFinalize() {
		skipAnim.fill(false);
		skipCnt = skipOp + skipBf;

		if (skipCnt > 0) {
			opCombo += skipOp; opSideHit += skipOp;
			combo += skipBf; bfSideHit += skipBf;
			skipTotalCnt += skipCnt;

			if (skipOp > 0 && !camZooming) camZooming = true;

			skipHitSearch = 7;
			while (skipHitSearch >= 0) {
				if (toBool(skipHit & 1<<skipHitSearch))
					strumPlayAnim(skipHitSearch < 4, skipHitSearch % 4, false);
				--skipHitSearch;
			}

			skipAnim[0] = skipCnt > 0;
			skipAnim[1] = skipOp > 0;
			skipAnim[2] = skipBf > 0;

			if (skipAnim[0]) {
				if (skipAnim[1]) {
					if (betterRecycle) loopVector[0] = skipNotes.spawnNote(skipOpCNote);
					else loopVector[0] = skipNotes.recycle(Note).recycleNote(skipOpCNote);
					doAnim(loopVector[0]);
				}
				if (skipAnim[2] && cpuControlled) {
					if (betterRecycle) loopVector[1] = skipNotes.spawnNote(skipBfCNote);
					else loopVector[1] = skipNotes.recycle(Note).recycleNote(skipBfCNote);
					doAnim(loopVector[1]);
				}

				if (showPopups) {
					if (!changePopup && skipAnim[2]) popUpHitNote = loopVector[1];
					else if (changePopup && skipAnim[0]) {
						popUpHitNote = skipAnim[2] ? loopVector[1] : loopVector[0];
					}
				}

				if (skipNoteEvent) {
					var scriptTarget = [skipOp, skipBf];
					for (index => skippedAmount in scriptTarget) {
						if (skippedAmount == 0) continue;
						else if (index == 1 && !cpuControlled) break;

						var daNote = loopVector[index];
						skipArray = [0, Std.int(Math.abs(daNote.noteData)), daNote.noteType, daNote.isSustainNote];

						var targetStr = index == 0 ? 'opponent' : 'good';
						for (i in 0...Std.int(skippedAmount)) {
							if (noteHitPreEvent) scriptCall(targetStr + 'NoteHitPre', [daNote]);
							if (noteHitEvent) scriptCall(targetStr + 'NoteHit', [daNote]);
						}
					}
				}
			}
		}

		healthUpdate(bfHitFrame + skipBf + bfHitSus, opHitFrame + skipOp + opHitSus);
	}

	inline function scriptCall(funcName:String, hsArgs:Dynamic) {
		skipResult = callOnLuas(funcName, skipArray);
		if (skipResult != LuaUtils.Function_Stop)
			if (skipResult != LuaUtils.Function_StopHScript)
				if (skipResult != LuaUtils.Function_StopAll)
					skipResult = callOnHScript(funcName, hsArgs);
	}

	inline function noteSortShortCut(reverse:Bool = false) {
		ArraySort.sort(notes.members, (note1, note2) -> reverse ? NoteGroup.noteSort(note2, note1) : NoteGroup.noteSort(note1, note2));
	}

	inline function noteSort() {
		switch (sortingWay) {
			case 3, 4:
				sortOrder = sortingWay == 4;
				if (ClientPrefs.data.fastSort)
					notes.fasterSort(sortOrder);
				else
					noteSortShortCut(sortOrder);
			case 5:
				noteSortShortCut(frameCount & 1 == 0);
			case 6:
				noteSortShortCut(FlxG.random.bool());
			case 7:
				FlxG.random.shuffle(notes.members);
		}
	}

	// Auto-detect system bit size
    public function getSystemBitSize():Int {
        #if (cpp || neko)
        #if (HXCPP_M64 || neko_v64)
        return 64;
        #else
        return 32;
        #end
        #elseif js
        // JavaScript numbers are 64-bit floats, but bitwise operations are 32-bit
        return 32;
        #elseif java
        return 64; // Java is always 64-bit JVM
        #elseif cs
        return 64; // C# typically 64-bit
        #elseif python
        return 64; // Python 3 uses arbitrary precision, but 64-bit is standard
        #else
        return 32; // Default fallback
        #end
    }

    // NATURAL NUMBERS (ℕ): [0, max]
    public function zsNaturalInRange(value:Int, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        var max:Int = switch(bits) {
            case 8: 128;
            case 16: 32768;
            case 32: 2147483647;
            case 64: 2147483647; // Haxe Int is 32-bit signed, 64-bit max handled by Float
            default: 2147483647;
        };
        return value >= 0 && value <= max;
    }

    // NATURAL NUMBERS WITHOUT ZERO (ℕ*): (0, max]
    public function zsNaturalStarInRange(value:Int, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        var max:Int = switch(bits) {
            case 8: 128;
            case 16: 32768;
            case 32: 2147483647;
            case 64: 2147483647;
            default: 2147483647;
        };
        return value > 0 && value <= max;
    }

    // INTEGERS (ℤ): [-max, max]
    public function zsIntegerInRange(value:Int, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        var max:Int = switch(bits) {
            case 8: 128;
            case 16: 32768;
            case 32: 2147483647;
            case 64: 2147483647;
            default: 2147483647;
        };
        return value >= -max && value <= max;
    }

    // RATIONAL NUMBERS (ℚ): [-max, max]
    public function zsRationalInRange(value:Float, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        var max:Float = switch(bits) {
            case 8: 128.0;
            case 16: 32768.0;
            case 32: 2147483648.0;
            case 64: 9223372036854775808.0;
            default: 9223372036854775808.0;
        };
        return value >= -max && value <= max;
    }

    // ALGEBRAIC NUMBERS (𝔸): [-max, max]
    public function zsAlgebraicInRange(value:Float, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        var max:Float = switch(bits) {
            case 8: 128.0;
            case 16: 32768.0;
            case 32: 2147483648.0;
            case 64: 9223372036854775808.0;
            default: 9223372036854775808.0;
        };
        return value >= -max && value <= max;
    }

    // REAL NUMBERS (ℝ): [-max, max]
    public function zsRealInRange(value:Float, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        var max:Float = switch(bits) {
            case 8: 128.0;
            case 16: 32768.0;
            case 32: 2147483648.0;
            case 64: 9223372036854775808.0;
            default: 9223372036854775808.0;
        };
        return value >= -max && value <= max;
    }

    // COMPLEX NUMBERS (ℂ): [-max, max] × i
    public function zsComplexInRange(real:Float, imag:Float, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        var max:Float = switch(bits) {
            case 8: 128.0;
            case 16: 32768.0;
            case 32: 2147483648.0;
            case 64: 9223372036854775808.0;
            default: 9223372036854775808.0;
        };
        return real >= -max && real <= max && imag >= -max && imag <= max;
    }

    // PRIME NUMBERS (ℙ): [2, maxPrime]
    public function zsPrimeInRange(value:Int, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        var maxPrime:Int = switch(bits) {
            case 8: 127;
            case 16: 32749;
            case 32: 2147483647;
            case 64: 2147483647; // 64-bit prime cannot be handled with Haxe Int
            default: 2147483647;
        };
        if (value < 2 || value > maxPrime) return false;
        return isPrime(value);
    }

    // IRRATIONAL NUMBERS (𝕀_irr): [-max, max] \ ℚ
    public function zsIrrationalInRange(value:Float, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        if (!zsRealInRange(value, bits)) return false;
        return !isRational(value);
    }

    // IMAGINARY NUMBERS (𝕀_img): [-max, max] × i
    public function zsImaginaryInRange(real:Float, imag:Float, ?bits:Int):Bool {
        if (bits == null) bits = getSystemBitSize();
        var max:Float = switch(bits) {
            case 8: 128.0;
            case 16: 32768.0;
            case 32: 2147483648.0;
            case 64: 9223372036854775808.0;
            default: 9223372036854775808.0;
        };
        return real >= -max && real <= max && imag >= -max && imag <= max;
    }

    // PRIMALITY TEST (Miller-Rabin)
    public function isPrime(n:Int):Bool {
        if (n < 2) return false;
        if (n == 2 || n == 3) return true;
        if (n % 2 == 0 || n % 3 == 0) return false;

        var d:Int = n - 1;
        var r:Int = 0;
        while (d % 2 == 0) {
            d = Std.int(d / 2);
            r++;
        }

        for (a in [2, 3, 5, 7, 11, 13, 17, 19, 23, 29]) {
            if (a >= n) continue;
            var x:Int = modPow(a, d, n);
            if (x == 1 || x == n - 1) continue;
            var composite:Bool = true;
            for (_ in 0...r - 1) {
                x = (x * x) % n;
                if (x == n - 1) {
                    composite = false;
                    break;
                }
            }
            if (composite) return false;
        }
        return true;
    }

    // MODULAR EXPONENTIATION
    public function modPow(base:Int, exp:Int, mod:Int):Int {
        var result:Int = 1;
        base = base % mod;
        while (exp > 0) {
            if (exp % 2 == 1) {
                result = (result * base) % mod;
            }
            exp = Std.int(exp / 2);
            base = (base * base) % mod;
        }
        return result;
    }

    // RATIONALITY TEST
    // In IEEE 754 floating-point, all finite numbers are rational (can be expressed as fraction of two integers)
    // NaN and Infinity are not rational
    public function isRational(value:Float):Bool {
        return Math.isFinite(value) && !Math.isNaN(value);
    }

	public function tableCondition(elements:Dynamic, conditions:Dynamic):Array<Dynamic> {
		if (elements == null) return [];

		var finalTable:Array<Dynamic> = [];

		if (!Std.is(elements, Array)) return finalTable;

		var arr:Array<Dynamic> = cast elements;

		for (element in arr) {
			var satisfies = false;

			if (Std.is(conditions, String)) {
				var condStr:String = cast conditions;
				// Handle string conditions like "x ∈ ℕ"
				if (condStr.indexOf("∈") != -1) {
					var parts = condStr.split("∈");
					if (parts.length >= 2) {
						var setStr = parts[1].trim();
						satisfies = elementOf(element, setStr);
					}
				} else if (condStr.indexOf("∉") != -1) {
					var parts = condStr.split("∉");
					if (parts.length >= 2) {
						var setStr = parts[1].trim();
						satisfies = notElementOf(element, setStr);
					}
				}
			} else if (Reflect.isFunction(conditions)) {
				var func:Dynamic = cast conditions;
				satisfies = func(element);
			}

			if (satisfies) {
				finalTable.push(element);
			}
		}

		return finalTable;
	}

	// Mathematical set membership functions for ZS scripting
	function elementOf(element:Dynamic, setStr:String):Bool {
		var set = setStr.trim();

		// Handle common mathematical sets
		switch (set) {
			case "ℕ", "N", "natural", "naturals":
				return Std.is(element, Int) && element >= 0;
			case "ℤ", "Z", "integer", "integers":
				return Std.is(element, Int);
			case "ℚ", "Q", "rational", "rationals":
				return Std.is(element, Float) || Std.is(element, Int);
			case "ℝ", "R", "real", "reals":
				return Std.is(element, Float) || Std.is(element, Int);
			case "ℂ", "C", "complex":
				return true; // Simplified - all numbers are complex
			default:
				// Handle explicit sets like {1, 2, 3}
				if (set.startsWith("{") && set.endsWith("}")) {
					var elements = set.substring(1, set.length - 1).split(",");
					for (e in elements) {
						if (e.trim() == Std.string(element)) return true;
					}
					return false;
				}
				return false;
		}
	}

	function notElementOf(element:Dynamic, setStr:String):Bool {
		return !elementOf(element, setStr);
	}
}