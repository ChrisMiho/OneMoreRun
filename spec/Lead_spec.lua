describe("Lead", function()
	local Lead

	before_each(function()
		Lead = LoadModel().Lead
	end)

	it("starts now when it has nothing else to go on", function()
		assert.equal(500, Lead.Start({}, 500, "Forgot", nil))
	end)

	it("starts when this character saw the leader go offline", function()
		assert.equal(450, Lead.Start({}, 500, "Forgot", 450))
	end)

	it("starts at a fresh logout note from another character", function()
		-- the alt logged in after the leader had already left
		local db = { leadOff = { at = 430, char = "Main" } }
		assert.equal(430, Lead.Start(db, 500, "Alt", nil))
	end)

	it("takes the earlier of the note and the time seen", function()
		local db = { leadOff = { at = 430, char = "Main" } }
		assert.equal(430, Lead.Start(db, 500, "Alt", 470))
		db.leadOff.at = 480
		assert.equal(470, Lead.Start(db, 500, "Alt", 470))
	end)

	it("ignores a note this character wrote, as on a reload as leader", function()
		local db = { leadOff = { at = 430, char = "Forgot" } }
		assert.equal(500, Lead.Start(db, 500, "Forgot", nil))
	end)

	it("ignores a note from an earlier swap", function()
		local db = { leadOff = { at = 500 - Lead.FRESH - 1, char = "Main" } }
		assert.equal(500, Lead.Start(db, 500, "Alt", nil))
	end)

	it("counts down two minutes and stops at zero", function()
		assert.equal(120, Lead.WAIT)
		assert.equal(60, Lead.Left(100, 160))
		assert.equal(0, Lead.Left(100, 400))
	end)

	it("reads the time left, then any moment", function()
		assert.equal("Party lead in 1:40", Lead.Label(100))
		assert.equal("Party lead in 0:05", Lead.Label(5))
		assert.equal("Party lead in 0:01", Lead.Label(0.4))
		assert.equal("Party lead any moment", Lead.Label(0))
	end)

	it("notes a logout and clears it", function()
		local db = {}
		Lead.Note(db, 300, "Main")
		assert.same({ at = 300, char = "Main" }, db.leadOff)
		Lead.Clear(db)
		assert.is_nil(db.leadOff)
	end)
end)
