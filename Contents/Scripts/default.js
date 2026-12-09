// Join Meeting: opens the video conference link of a meeting that starts
// within LEAD_MINUTES or is in progress. If several meetings qualify, lists
// them to pick from. Google Meet links open in Google Chrome, all other links
// in their default app.
//
// Calendar events are read by the bundled active-meetings helper (EventKit).

const LEAD_MINUTES = 10;
const HELPER = Action.path + '/Contents/Scripts/active-meetings';
const CHROME = 'com.google.Chrome';

function run() {
  let result;
  try {
    result = JSON.parse(LaunchBar.execute(HELPER, String(LEAD_MINUTES)));
  } catch (error) {
    return message('Could not read calendar events', String(error));
  }
  if (!result.calendarAccess) {
    return message(
      'LaunchBar needs full access to your calendars',
      'System Settings › Privacy & Security › Calendars'
    );
  }

  const meetings = result.meetings;
  if (meetings.length === 0) {
    return message(
      'No meeting to join',
      `No meeting with a video link starts within ${LEAD_MINUTES} minutes`,
      'symbol:video.slash'
    );
  }
  if (meetings.length === 1) {
    join(meetings[0].url);
    return;
  }
  return meetings.map((meeting) => ({
    title: meeting.title || 'Untitled meeting',
    subtitle: `${meeting.service} · ${time(meeting.start)} – ${time(meeting.end)}`,
    alwaysShowsSubtitle: true,
    label: startsIn(meeting.start),
    icon: 'symbol:video',
    action: 'join',
    actionArgument: meeting.url,
  }));
}

// Also called by LaunchBar when a listed meeting is selected (item action).
function join(url) {
  if (/^https?:\/\/meet\.google\.com\//i.test(url)) {
    LaunchBar.openURL(url, CHROME);
  } else {
    LaunchBar.openURL(url);
  }
}

function message(title, subtitle, icon = 'symbol:exclamationmark.triangle') {
  return [{ title, subtitle, alwaysShowsSubtitle: true, icon }];
}

function time(ms) {
  return LaunchBar.formatDate(new Date(ms), { dateStyle: 'none', timeStyle: 'short' });
}

function startsIn(ms) {
  const minutes = Math.ceil((ms - Date.now()) / 60000);
  return minutes > 0 ? `in ${minutes} min` : 'now';
}
