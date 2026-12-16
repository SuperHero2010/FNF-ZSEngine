package options;

class GameplaySettingsSubState extends BaseOptionsMenu
{
	var ghostRate:Option;
	var timerMethod:Option;
	var accuracyOption:Option;
	var holdTime:Float = 0.5;

	public function new()
	{
		title = Language.getPhrase('gameplay_menu', 'Gameplay Settings');
		rpcTitle = 'Gameplay Settings Menu'; //for Discord Rich Presence

		//I'd suggest using "Downscroll" as an example for making your own option since it is the simplest here
		var option:Option = new Option('Downscroll', //Name
			'If checked, notes go Down instead of Up, simple enough.', //Description
			'downScroll', //Save data variable name
			BOOL); //Variable type
		addOption(option);

		var option:Option = new Option('Middlescroll',
			'If checked, your notes get centered.',
			'middleScroll',
			BOOL);
		addOption(option);

		var option:Option = new Option('Reverse Side',
			'If checked, opponent and player sides are swapped.\nAlso, Health Bar and Health Icons are swapped.',
			'reversedSide',
			BOOL);
		addOption(option);

		var option:Option = new Option('Opponent Notes',
			'If unchecked, opponent notes get hidden.',
			'opponentStrums',
			BOOL);
		addOption(option);

		var option:Option = new Option('Ghost Tapping',
			"If checked, you won't get misses from pressing keys\nwhile there are no notes able to be hit.",
			'ghostTapping',
			BOOL);
		addOption(option);

		var option:Option = new Option('Remove Overlapped Notes',
			"If checked, the game skips loading notes which are hidden behind the others.",
			'skipGhostNotes',
			BOOL);
		addOption(option);

		var option:Option = new Option('- Threshold:',
			"Threshold of the option above.\nDisplayed in milliseconds, but configurable in microseconds.",
			'ghostRange',
			FLOAT);
		option.displayFormat = '%v ms';
		option.scrollSpeed = 0.1;
		option.minValue = 0.001;
		option.maxValue = 1000;
		option.changeValue = 0.001;
		option.decimals = 3;
		addOption(option);
		option.onChange = onRangeUpdateRate;
		ghostRate = option;

		var option:Option = new Option('Overlapped Density',
			"Gives overlapped notes a density value, at the cost of breaking the rendering counter's consistency.\nCAUTION: If this option is changed, going back to PlayState will reload the entire chart!",
			'ghostDensity',
			BOOL);
		addOption(option);
		option.onChange = onChangeSimulation;

		var option:Option = new Option('Auto Pause',
			"If checked, the game automatically pauses if the screen isn't on focus.",
			'autoPause',
			BOOL);
		addOption(option);
		option.onChange = onChangeAutoPause;

		var option:Option = new Option('Health Drain',
			"If checked, opponent notes will drain your health.\nIt'll conflict with the Lua/Haxe/ZS health drain scripts",
			'healthDrain',
			BOOL);
		addOption(option);

		var option:Option = new Option('Disable Reset Button',
			"If checked, pressing Reset won't do anything.",
			'noReset',
			BOOL);
		addOption(option);

		var option:Option = new Option('Accurate Song Position',
			"If checked, songPosition supports microSeconds.\nThis won't work on very old CPUs.",
			'nanoPosition',
			BOOL);
		option.onChange = onChangeCounterMethod;
		timerMethod = option;
		addOption(option);

		var option:Option = new Option('Song Resync Threshold',
			"Smaller values improve the sync accuracy, but It makes pop noises.\nLarger values reduce those noises, but the song may desync more and more.",
			'syncThreshold',
			INT);
		option.displayFormat = '%v ms';
		option.scrollSpeed = 20;
		option.minValue = 1;
		option.maxValue = 1000;
		option.changeValue = 1;
		option.decimals = 0;
		option.onChange = onAccuracyUpdateRate;
		addOption(option);

		/* Uncomment this if you want to add the "Sustains as One Note" option
		var option:Option = new Option('Sustains as One Note',
			"If checked, Hold Notes can't be pressed if you miss,\nand count as a single Hit/Miss.\nUncheck this if you prefer the old Input System.",
			'guitarHeroSustains',
			BOOL);
		addOption(option);
		*/

		var option:Option = new Option('Botplay Text Location: ',
			'Change the Botplay Text Location.',
			'botplayPlace',
			STRING, ["Time Bar", "Health Bar",]);
		addOption(option);

		var option:Option = new Option('CPU Hit Notes',
			'If checked, both opponent and botplay sides will hit notes by coordinates.\nOtherwise they will hit notes normally.',
			'cpuHitNotes',
			BOOL);
		addOption(option);

		var option:Option = new Option('Use ZS Scripts',
			'If checked, use ZS scripts. Otherwise they won\'t work',
			'zsScript',
			BOOL);
		addOption(option);

		var option:Option = new Option('Hitsound Volume',
			'Funny notes does \"Tick!\" when you hit them.',
			'hitsoundVolume',
			PERCENT);
		addOption(option);
		option.scrollSpeed = 1.6;
		option.minValue = 0.0;
		option.maxValue = 1;
		option.changeValue = 0.1;
		option.decimals = 1;
		option.onChange = onChangeHitsoundVolume;

		var option:Option = new Option('Rating Offset',
			'Changes how late/early you have to hit for a "Sick!"\nHigher values mean you have to hit later.',
			'ratingOffset',
			INT);
		option.displayFormat = '%vms';
		option.scrollSpeed = 20;
		option.minValue = -30;
		option.maxValue = 30;
		addOption(option);

		var option:Option = new Option('Sick! Hit Window',
			'Changes the amount of time you have\nfor hitting a "Sick!" in milliseconds.',
			'sickWindow',
			FLOAT);
		option.displayFormat = '%vms';
		option.scrollSpeed = 15;
		option.minValue = 15.0;
		option.maxValue = 45.0;
		option.changeValue = 0.1;
		addOption(option);

		var option:Option = new Option('Good Hit Window',
			'Changes the amount of time you have\nfor hitting a "Good" in milliseconds.',
			'goodWindow',
			FLOAT);
		option.displayFormat = '%vms';
		option.scrollSpeed = 30;
		option.minValue = 15.0;
		option.maxValue = 90.0;
		option.changeValue = 0.1;
		addOption(option);

		var option:Option = new Option('Bad Hit Window',
			'Changes the amount of time you have\nfor hitting a "Bad" in milliseconds.',
			'badWindow',
			FLOAT);
		option.displayFormat = '%vms';
		option.scrollSpeed = 60;
		option.minValue = 15.0;
		option.maxValue = 135.0;
		option.changeValue = 0.1;
		addOption(option);

		var option:Option = new Option('Safe Frames',
			'Changes how many frames you have for\nhitting a note earlier or late.',
			'safeFrames',
			FLOAT);
		option.scrollSpeed = 5;
		option.minValue = 2;
		option.maxValue = 10;
		option.changeValue = 0.1;
		addOption(option);

		super();
	}

	function onChangeHitsoundVolume()
		FlxG.sound.play(Paths.sound('hitsound'), ClientPrefs.data.hitsoundVolume);

	function onChangeAutoPause()
		FlxG.autoPause = ClientPrefs.data.autoPause;

	function onRangeUpdateRate()
	{
		ghostRate.scrollSpeed = interpolate(0.1, 1000.0, (holdTime - 0.5) / 8.0, 5.0);
	}

	function onChangeSimulation()
	{
		if (states.PlayState.instance != null)
			states.PlayState.instance.loaded = false;
	}

	function onChangeCounterMethod()
	{
		if (timerMethod.getValue() == true) {
			var check:Float = CoolUtil.getNanoTime();
			if (check == 0) {
				CoolUtil.showPopUp("This device doesn't support this feature.", "Error");
				FlxG.sound.play(Paths.sound('cancelMenu'), ClientPrefs.data.sfxVolume);
				timerMethod.setValue(false);
			}
		}
	}

	function onAccuracyUpdateRate()
	{
		accuracyOption.scrollSpeed = interpolate(20, 10000.0, (holdTime - 0.5) / 5.0, 5.0);
	}
}