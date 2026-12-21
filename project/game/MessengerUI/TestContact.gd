class_name TestContact
extends RefCounted

# A contact with a contract, for testing missions by hand (F7 prints the
# story state). The start menu and the hub both add it; the Messenger is an
# autoload, so it is made once and survives scene changes. To leave it out of
# a release, make add() do nothing.

const NAME := "Lady Volk"


static func add() -> void:
	if Messenger.has_contact(NAME):
		return
	var contact := ContactData.new()
	contact.name = NAME
	contact.add_message("Hey. I have a job for you.")
	contact.add_message("Three targets. Extract alive.")

	var mission := MissionData.new()
	mission.mission_name = "Lady Volk Contract"
	mission.add_objective("kill", "Eliminate 3 targets", 3)
	mission.add_objective("extract", "Extract from arena", 1)
	mission.story_effects = {"flags": {"test_volk_contract_done": true}}

	# Only offered once the contract has been completed. It's both a follow-up
	# to "I'm in." (picking a reply replaces the pending ones) and a top-level
	# reply (for after a restart, when the contact is rebuilt).
	var more_work := {
		"text": "Got any more work?",
		"next_replies": [],
		"requires": {"flags": {"test_volk_contract_done": true}},
	}
	contact.add_reply_option("I'm in.", [more_work], mission,
			{"flags": {"test_volk_contract_accepted": true}})
	contact.add_reply_option("Not interested.")
	contact.pending_replies.append(more_work)
	Messenger.add_contact(contact)
