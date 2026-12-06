import NowPlayingKit
import SapphireWidgets
import SwiftUI

/// The shared services widgets read from the environment. Each runs only while a widget on screen uses it.
struct WidgetServices {
    let nowPlaying: NowPlayingState
    let battery = BatteryState()
    let system = SystemStatsState()
    let topApps = TopAppsState()
    let devices = DeviceBatteriesState()
    let weather = WeatherState()
    let calendar = CalendarState()
    let reminders = RemindersState()
    let focus = FocusTimerState()
    let habits = HabitStore()
    let shortcuts = ShortcutsRunner()
    let themeColors = ThemeColors()
    let bass = BassMeter()
}

extension View {
    /// Gives widgets every service they might read. Everywhere widgets are shown uses this, so a new service only
    /// has to be added here.
    func widgetServices(_ services: WidgetServices) -> some View {
        environment(services.nowPlaying)
            .environment(services.battery)
            .environment(services.system)
            .environment(services.topApps)
            .environment(services.devices)
            .environment(services.weather)
            .environment(services.calendar)
            .environment(services.reminders)
            .environment(services.focus)
            .environment(services.habits)
            .environment(services.shortcuts)
            .environment(services.themeColors)
            .environment(services.bass)
    }
}
