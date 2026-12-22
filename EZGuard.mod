<?xml version="1.0" encoding="UTF-8"?>
<ModuleFile xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
	<UiMod name="EZGuard" version="1.38" date="22/12/2026" >
		<Author name="Talladego" email="" />
		<Description text="EZGuard" />
		<VersionSettings gameVersion="1.4.8" windowsVersion="1.0" savedVariablesVersion="1.0" />

		<Dependencies>
			<Dependency name="EA_ActionBars" />
			<Dependency name="EASystem_Utils" />
			<Dependency name="EASystem_WindowUtils" />
			<Dependency name="EATemplate_DefaultWindowSkin" />
			<Dependency name="EA_SettingsWindow" />
			<Dependency name="LibSlash" />
		</Dependencies>

		<Files>
			<File name="EZGuardConfig.xml" />
			<File name="EZGuard.lua" />
		</Files>

		<SavedVariables>
			<SavedVariable name="EZGuard.Settings" />
		</SavedVariables>

		<OnInitialize>
			<CallFunction name="EZGuard.Initialize" />
			<CreateWindow name="EZGuardConfig" show="false" />
		</OnInitialize>

		<OnUpdate>
			<CallFunction name="EZGuard.OnUpdate" />
		</OnUpdate>

		<OnShutdown>
			<CallFunction name="EZGuard.OnShutdown" />
		</OnShutdown>
	</UiMod>
</ModuleFile>
