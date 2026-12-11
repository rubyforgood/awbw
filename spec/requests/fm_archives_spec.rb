require "rails_helper"

RSpec.describe "FM archives", type: :request do
  let(:admin) { create(:user, :admin) }

  describe "GET /fm_archives/:id" do
    before { sign_in admin }

    context "with related records" do
      let!(:rolodex) { FmRolodex.create!(fm_id: "ROL1", data: { "ID" => "ROL1" }) }
      let!(:funding) { FmFunding.create!(fm_id: "FND1", data: { "RecordID" => "FND1", "FunderID" => "ROL1" }) }

      it "lists a rolodex record's funding under related records" do
        get fm_archive_path(rolodex.fm_id, table: "rolodexes")

        expect(response.body).to include("Funding (1)", "table=fundings")
      end

      it "names each related record beside its ID" do
        funding.update!(data: funding.data.merge("Purpose" => "Art supplies", "AmountGranted" => "500"))

        get fm_archive_path(rolodex.fm_id, table: "rolodexes")

        expect(response.body).to match(%r{>FND1</span>\s*<span[^>]*>Art supplies — \$500 grant</span>})
      end
    end

    it "links back to the not-imported list it was opened from, on the same kind and page" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006" })

      get fm_archive_path("00006", table: "rolodexes", return_to: "filemaker_not_imported", kind: "people", page: 3)

      expect(response.body).to include("Back to not imported")
      expect(response.body).to include(CGI.escapeHTML(admin_data_health_filemaker_not_imported_path(kind: "people", page: 3)))
    end

    it "shows a rolodex record's fields under group headings, most important first" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006", "Comments" => "Met at training", "LastName" => "Archer" })

      get fm_archive_path("00006", table: "rolodexes")

      expect(response.body).to match(/Identity.*LastName.*Notes.*Comments.*Record keeping/m)
    end

    it "lists a rolodex record's phones and addresses in their own card" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006", "EMail" => "abe@example.com", "PrimaryPhoneID" => "PH1" })
      FmPhoneNumber.create!(fm_id: "PH1", data: { "RolodexID" => "00006", "PhoneType" => "Work", "PhoneNumber" => "(213) 555-0101" })
      FmAddress.create!(fm_id: "AD1", data: { "RolodexID" => "00006", "AddrsLine1" => "88 Rose Ave", "AddrsCity" => "Venice" })

      get fm_archive_path("00006", table: "rolodexes")

      expect(response.body).to match(/Phones &amp; addresses.*Phones.*\(213\) 555-0101.*Addresses.*88 Rose Ave, Venice.*Record keeping/m)
      expect(response.body).to include("table=phone_numbers", "table=addresses")
      expect(response.body).to match(%r{Work\s*<a[^>]*href="#{Regexp.escape(fm_archive_path("PH1", table: "phone_numbers"))}"[^>]*>PH1</a>\s*<span[^>]*>Primary</span>})
      expect(response.body).not_to include("PrimaryPhoneID</dt>")
    end

    it "shows a one-field subcard as a single row, its heading beside the value" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006", "MailingList" => "Yes" })

      get fm_archive_path("00006", table: "rolodexes")

      expect(response.body).to match(%r{<h3[^>]*>Mailing list</h3>\s*<span[^>]*>Yes</span>})
      expect(response.body).not_to include("MailingList</dt>")
    end

    it "lists a rolodex person's facilitator and job affiliations side by side" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006" })
      FmOrganization.create!(fm_id: "ORG1", data: { "OrgName" => "Sample Shelter" })
      FmProject.create!(fm_id: "P1", data: { "ProjectName" => "Adult Windows", "OrgID" => "ORG1" })
      FmPeopleToOrganization.create!(fm_id: "R1", data: { "PersonID" => "00006", "OrgID" => "ORG1", "Title" => "Case Manager" })
      FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "00006", "ProjectID" => "P1", "Role" => "Facilitator" })

      get fm_archive_path("00006", table: "rolodexes")

      expect(response.body).to match(/Affiliations.*lg:grid-cols-2.*Facilitator affiliation.*PS1.*Adult Windows at Sample Shelter.*Job affiliation.*Case Manager.*R1.*Sample Shelter/m)
    end

    context "with a person who facilitates and works at the same organization" do
      before do
        FmOrganization.create!(fm_id: "ORG1", data: { "OrgName" => "Sample Shelter" })
        FmProject.create!(fm_id: "P1", data: { "ProjectName" => "Adult Windows", "OrgID" => "ORG1" })
        FmProject.create!(fm_id: "P2", data: { "ProjectName" => "Teen Windows", "OrgID" => "ORG2" })
        FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "00006", "ProjectID" => "P1", "Role" => "Leader", "DateEntered" => "2021-03-30 00:00:00" })
        FmPersonnel.create!(fm_id: "PS2", data: { "PersonID" => "00006", "ProjectID" => "P2", "Role" => "Leader" })
        FmPersonnel.create!(fm_id: "PS3", data: { "PersonID" => "00007", "ProjectID" => "P1", "Role" => "Leader" })
        FmPeopleToOrganization.create!(fm_id: "67001", data: { "PersonID" => "00006", "OrgID" => "ORG1", "Title" => "Case Manager", "DateEntered" => "2021-03-30 00:00:00" })
        FmPeopleToOrganization.create!(fm_id: "67002", data: { "PersonID" => "00006", "OrgID" => "ORG2" })
      end

      { "people_to_organizations" => "67001", "personnels" => "PS1" }.each do |table, fm_id|
        it "shows their facilitator affiliation left of their job affiliation, each with its dates, on #{table}" do
          get fm_archive_path(fm_id, table: table)

          cards = response.body.split("Related Records").first
          expect(cards).to match(/lg:grid-cols-2.*Facilitator affiliation.*PS1.*Entered 2021-03-30.*Job affiliation.*67001.*Entered 2021-03-30/m)
          expect(cards.scan("This record").size).to eq(1)
          expect(cards).not_to match(/PS2|PS3|67002/)
        end

        it "lists only their affiliations at other organizations under related records on #{table}" do
          get fm_archive_path(fm_id, table: table)

          frames = Nokogiri::HTML(response.body).css("turbo-frame[id^='backlink_']").index_by { |frame| frame["id"] }
          expect(frames["backlink_fm_personnels"].css("a .font-mono").map(&:text)).to eq([ "PS2" ])
          expect(frames["backlink_fm_people_to_organizations"].css("a .font-mono").map(&:text)).to eq([ "67002" ])
        end
      end

      it "links notes and comments on the other rows its card lists, leaving its own notes to the notes card" do
        FmPersonnel.find_by_fm_id("PS1").update!(data: FmPersonnel.find_by_fm_id("PS1").data.merge("Notes" => "Own notes"))
        job = FmPeopleToOrganization.find_by_fm_id("67001")
        job.update!(data: job.data.merge("Notes" => "Best by email"))
        create(:affiliation, filemaker_code: "67001").comments.create!(body: "Called in May")

        get fm_archive_path("PS1", table: "personnels")

        titles = Nokogiri::HTML(response.body).css("section a[title]").map { |link| link["title"] }
        expect(titles).to include("Best by email", "Called in May")
        expect(titles).not_to include("Own notes")
      end
    end

    it "lists a primary phone or address the archive lacks as not found" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006", "PrimaryPhoneID" => "75999", "WorksiteAddrsID" => "74999" })

      get fm_archive_path("00006", table: "rolodexes")

      expect(response.body).to match(%r{<span[^>]*line-through[^>]*title="No FM record found"[^>]*>75999</span>\s*<span[^>]*>Primary</span>.*Not found in FM data}m)
      expect(response.body).to match(%r{>74999</span>\s*<span[^>]*>Worksite</span>.*Not found in FM data}m)
    end

    it "lists every field and association a rolodex record can hold below its cards" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006" })

      get fm_archive_path("00006", table: "rolodexes")

      expect(response.body).to match(/Record keeping.*Available fields &amp; associations.*FacilitatorSinceYear.*OrgID.*Organizations.*Workshops Authored.*AuthorID/m)
    end

    it "hides blank fields from the cards but keeps them, grayed, in the field reference" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006", "LastName" => "Archer", "MiddleName" => "", "zcSort" => "" })

      get fm_archive_path("00006", table: "rolodexes")

      cards, reference = response.body.split("Available fields &amp; associations")
      expect(cards).to include("LastName")
      expect(cards).not_to include("MiddleName", "zcSort")
      expect(reference).to match(/<span class="[^"]*text-gray-400[^"]*"[^>]*>MiddleName</)
      expect(reference).to match(/<span class="[^"]*text-gray-700[^"]*"[^>]*>LastName</)
      expect(reference).to match(/Other fields.*zcSort/m)
    end

    it "strikes through a linked ID with no archive record, and links the rest" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006", "OrgID" => "ORG90999", "PrimaryContactID" => "00007" })
      FmRolodex.create!(fm_id: "00007")

      get fm_archive_path("00006", table: "rolodexes")

      expect(response.body).to match(%r{<span[^>]*line-through[^>]*title="No FM record found"[^>]*>ORG90999</span>})
      expect(response.body).to include(fm_archive_path("00007", table: "rolodexes"))
      expect(response.body).not_to include(fm_archive_path("ORG90999", table: "organizations"))
    end

    it "marks related tables the portal has its own records for in orange, naming the counterpart" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006" })
      FmWorkshopLog.create!(fm_id: "76001", data: { "LeaderID" => "00006" })
      FmAddress.create!(fm_id: "74001", data: { "RolodexID" => "00006" })
      FmFunding.create!(fm_id: "FND1", data: { "FunderID" => "00006" })
      FmNote.create!(fm_id: "N1", data: { "RolodexID" => "00006" })
      FmVolunteer.create!(fm_id: "V1", data: { "VRecID" => "00006" })
      FmActivity.create!(fm_id: "A1", data: { "ID" => "00006" })

      get fm_archive_path("00006", table: "rolodexes")

      frame = ->(table) { response.body[/<turbo-frame[^>]*id="backlink_#{table}".*?<\/turbo-frame>/m] }
      expect(frame.call("fm_workshop_logs")).to include("bg-orange-100", "In the portal as workshop logs")
      expect(frame.call("fm_addresses")).to include("bg-orange-100", "In the portal as addresses")
      expect(frame.call("fm_fundings")).to include("bg-orange-100", "In the portal as grant periods")
      expect(frame.call("fm_activities")).to include("bg-orange-100", "In the portal as communications")
      expect(frame.call("fm_notes")).to include("bg-orange-100", "In the portal as comments")
      expect(frame.call("fm_volunteers")).not_to include("bg-orange-100", "In the portal")

      reference = response.body.split("Records pointing here").last
      expect(reference).to match(%r{<li class="[^"]*bg-orange-100[^"]*">\s*<a[^>]*>Workshop Logs</a>})
      expect(reference).to match(%r{>Personnel</a>\s*<span[^>]*>\(Affiliations\)</span>})
      expect(reference).not_to include("(Workshop logs)")
      expect(reference).to match(%r{>Contacts</a>.*ContacteeID</span>\s*<span[^>]*>Data from 2003–2018</span>}m)
      expect(reference).to match(%r{>Funding</a>\s*<span[^>]*>\(Grant periods\)</span>})
      expect(reference).not_to match(%r{<li class="[^"]*bg-orange-100[^"]*">\s*<a[^>]*>Volunteer Records</a>})
    end

    it "leaves related records unhighlighted on tables without cards" do
      FmEvent.create!(fm_id: "E1")
      FmParticipant.create!(fm_id: "72001", data: { "EventID" => "E1" })

      get fm_archive_path("E1", table: "events")

      expect(response.body).to include("backlink_fm_participants")
      expect(response.body).not_to include("bg-orange-100")
    end

    it "marks fields that import straight into a portal column orange, naming the column" do
      FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006", "FirstName" => "Abe", "Gender" => "F" })

      get fm_archive_path("00006", table: "rolodexes")

      reference = response.body.split("Available fields &amp; associations").last
      expect(reference).to match(%r{<span class="[^"]*bg-orange-100[^"]*" title="Imports to people.first_name">FirstName</span>})
      expect(reference).to match(%r{<span class="[^"]*bg-white[^"]*">Gender</span>})
      expect(reference).to match(%r{<span class="[^"]*bg-white[^"]*">ID</span>})
      expect(reference).to match(%r{<span class="[^"]*bg-orange-100[^"]*" title="Imports to people.created_at">DateEntered</span>})
      expect(reference).to match(%r{title="Imports to people.created_by_id">EnteredBy\*</span>})
      expect(reference).to include("* Needs a FileMaker staff → portal user lookup")
      expect(reference).to match(%r{title="Imports to people.email or people.email_2 \(the slot EMail lands in\)">EmailPrimary</span>})
      expect(reference).to match(%r{title="Imports to people.email">EMail</span>})
    end

    it "leaves the field reference off tables without field groups" do
      FmEvent.create!(fm_id: "E1")

      get fm_archive_path("E1", table: "events")

      expect(response.body).not_to include("Available fields")
    end

    it "links a note's LinkID by its context, leaving its other fields unlinked" do
      FmProject.create!(fm_id: "P1", data: { "ProjectName" => "Adult Windows" })
      FmNote.create!(fm_id: "N1", data: { "Context" => "Project", "LinkID" => "P1", "Subject" => "Site visit" })

      get fm_archive_path("N1", table: "notes")

      expect(response.body).to include(fm_archive_path("P1", table: "projects"))
      expect(response.body).not_to include("Site visit</span>", "line-through")
    end

    it "links a payment's RefID to the table its prefix names" do
      FmEvent.create!(fm_id: "E1", data: { "Title" => "Spring Art Auction" })
      FmPayment.create!(fm_id: "D1", data: { "RefID" => "E1" })

      get fm_archive_path("D1", table: "payments")

      expect(response.body).to include(fm_archive_path("E1", table: "events"))
    end

    it "shows a linked field's ID beside its label and the record's name as the link" do
      FmOrganization.create!(fm_id: "ORG1", data: { "OrgName" => "Sample Shelter" })
      FmProject.create!(fm_id: "P1", data: { "OrgID" => "ORG1" })

      get fm_archive_path("P1", table: "projects")

      path = Regexp.escape(fm_archive_path("ORG1", table: "organizations"))
      expect(response.body).to match(%r{OrgID\s*<a[^>]*href="#{path}"[^>]*>ORG1</a>\s*</dt>\s*<dd[^>]*>\s*<a[^>]*href="#{path}"[^>]*>Sample Shelter</a>})
    end

    it "marks a linked field whose record the archive lacks as not found" do
      FmProject.create!(fm_id: "P1", data: { "OrgID" => "ORG9" })

      get fm_archive_path("P1", table: "projects")

      expect(response.body).to match(%r{OrgID\s*<span[^>]*line-through[^>]*>ORG9</span>.*Not found in FM data}m)
    end

    it "links each ID in a field that lists several" do
      FmRolodex.create!(fm_id: "00901", data: { "FirstName" => "Avery", "LastName" => "Sample" })
      FmRolodex.create!(fm_id: "00902", data: { "FirstName" => "Blake", "LastName" => "Sample" })
      FmActivity.create!(fm_id: "A1", data: { "ID" => "00901\r00902\n00999" })

      get fm_archive_path("A1", table: "activities")

      expect(response.body).to include(fm_archive_path("00901", table: "rolodexes"), fm_archive_path("00902", table: "rolodexes"))
      expect(response.body).to include("Avery Sample", "Blake Sample")
      expect(response.body).to match(%r{<span[^>]*line-through[^>]*>00999</span>\s*<span[^>]*>Not found in FM data</span>})
    end

    it "tucks a long list of IDs behind a toggle after the first few" do
      ids = (1..15).map { |i| format("%05d", i) }
      FmActivity.create!(fm_id: "A1", data: { "ID" => ids.join("\n") })

      get fm_archive_path("A1", table: "activities")

      expect(response.body).to match(%r{>00010</span>.*<details.*Show 5 more.*>00011</span>}m)
    end

    it "links each rolodex ID a group lists as its members" do
      FmRolodex.create!(fm_id: "00901")
      FmGroup.create!(fm_id: "G1", data: { "GroupMemberIDs" => "00901¶00902" })

      get fm_archive_path("G1", table: "groups")

      expect(response.body).to include(fm_archive_path("00901", table: "rolodexes"))
      expect(response.body).to match(%r{line-through[^>]*>00902</span>})
    end

    it "heads the page with the record's name and table" do
      FmOrganization.create!(fm_id: "ORG1", data: { "OrgName" => "Sunrise Shelter" })

      get fm_archive_path("ORG1", table: "organizations")

      expect(response.body).to match(%r{<h1[^>]*>Sunrise Shelter</h1>})
      expect(response.body).to include("Organizations &middot; FM ID: ORG1")
    end

    it "lists every field and association an organization record can hold, marking what the import fills" do
      FmOrganization.create!(fm_id: "ORG1", data: { "OrgName" => "Sunrise Shelter", "Comments" => "Met at a conference" })

      get fm_archive_path("ORG1", table: "organizations")

      cards, reference = response.body.split("Available fields &amp; associations")
      expect(cards).to match(/Organization.*Sunrise Shelter.*Notes.*Met at a conference/m)
      expect(cards).not_to include("FundingPriorities")
      expect(reference).to match(/Record keeping.*ModificationDateTime/m)
      expect(reference).to match(/<span class="[^"]*bg-orange-100[^"]*text-gray-700[^"]*" title="Imports to organizations.name">OrgName</)
      expect(reference).to match(/<span class="[^"]*bg-white[^"]*text-gray-400[^"]*"[^>]*>FundingPriorities</)
      expect(reference).to include("CreatedBy*")
      expect(reference).to match(/Rolodexes.*\(People\).*via.*OrgID/m)
    end

    it "groups a project's fields and references every one, with none marked as imported" do
      FmProject.create!(fm_id: "P1", data: { "ProjectName" => "Adult Windows", "City" => "Venice", "EnteredBy" => "Sample Staff" })
      FmPersonnel.create!(fm_id: "PS1", data: { "ProjectID" => "P1" })

      get fm_archive_path("P1", table: "projects")

      cards, reference = response.body.split("Available fields &amp; associations")
      fields, associations = reference.split("Linked from this record")
      expect(cards).to match(/>Project<.*Adult Windows.*>Location<.*Venice.*>Record keeping<.*Sample Staff/m)
      expect(cards).to match(/id="backlink_fm_personnels"[^>]*>.*In the portal as affiliations/m)
      expect(cards).not_to include("CloseDate")
      expect(fields).to match(/<span class="[^"]*bg-white[^"]*text-gray-400[^"]*"[^>]*>CloseDate</)
      expect(fields).not_to include("bg-orange-100")
      expect(associations).to match(%r{>Personnel</a>\s*<span[^>]*>\(Affiliations\)</span>})
    end

    it "groups a funding record's fields and references every one, with none marked as imported" do
      FmFunding.create!(fm_id: "F1581", data: { "NameTemp" => "Annual Fund", "AmountGranted" => "20000", "StartDate" => "01/01/2019",
                                                "EnteredBy" => "Sample Staff", "zcTotal" => "1" })

      get fm_archive_path("F1581", table: "fundings")

      cards, reference = response.body.split("Available fields &amp; associations")
      fields, associations = reference.split("Linked from this record")
      expect(cards).to match(/>Funding<.*Annual Fund.*>Amounts &amp; budget<.*20000.*>Dates<.*01\/01\/2019.*>Record keeping<.*Sample Staff/m)
      expect(cards).not_to include("ReportDueDate")
      expect(fields).to match(/<span class="[^"]*bg-white[^"]*text-gray-700[^"]*"[^>]*>AmountGranted</)
      expect(fields).to match(/<span class="[^"]*bg-white[^"]*text-gray-400[^"]*"[^>]*>ReportDueDate</)
      expect(fields).to match(/Other fields.*zcTotal/m)
      expect(fields).not_to include("bg-orange-100")
      expect(associations).to match(/Records pointing here.*Allocations.*FundingRecID/m)
    end

    it "groups a personnel record's fields and references every one, marking what the import fills" do
      FmPersonnel.create!(fm_id: "PS1", data: { "Name" => "Archie Coded", "Role" => "Leader", "DateEntered" => "2019-03-30", "EnteredBy" => "Sample Staff" })

      get fm_archive_path("PS1", table: "personnels")

      cards, reference = response.body.split("Available fields &amp; associations")
      expect(cards).to match(/Facilitator affiliation.*Leader.*Record keeping.*Sample Staff.*2019-03-30/m)
      expect(cards).not_to include("AgreementStatus")
      expect(reference).to match(/<span class="[^"]*bg-white[^"]*text-gray-400[^"]*"[^>]*>AgreementStatus</)
      expect(reference).to match(%r{title="Imports to affiliations.start_date and affiliations.created_at">DateEntered</span>})
      expect(reference).to match(%r{title="Imports to affiliations.created_by_id">EnteredBy\*</span>})
      expect(reference).to match(/Records pointing here.*Form submissions.*PersonnelID/m)
      expect(reference).not_to include("Person’s other")
    end

    it "groups a people-to-organizations record's fields and references every one, with none marked as imported" do
      FmPeopleToOrganization.create!(fm_id: "67001", data: { "Title" => "Case Manager", "DateEntered" => "2021-03-30 00:00:00", "ModifiedBy" => "Sample Staff" })

      get fm_archive_path("67001", table: "people_to_organizations")

      cards, reference = response.body.split("Available fields &amp; associations")
      expect(cards).to match(/>Affiliations<.*Facilitator affiliation<.*None in the archive.*Job affiliation<.*Case Manager.*Record keeping.*2021-03-30.*Sample Staff/m)
      expect(cards).not_to include("ModificationTimeStamp")
      expect(reference).to match(/<span class="[^"]*text-gray-400[^"]*"[^>]*>ModificationTimeStamp</)
      expect(reference).to match(%r{<span class="[^"]*bg-white[^"]*">Title</span>})
      expect(reference).not_to include("bg-orange-100", "ModifiedBy*", "Records pointing here")
    end

    it "links back to the portal people carrying the archive code" do
      FmRolodex.create!(fm_id: "00006")
      person = create(:person, first_name: "Archie", last_name: "Coded", filemaker_code: "00012, 00006")
      create(:person, filemaker_code: "000066")

      get fm_archive_path("00006", table: "rolodexes")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(person_path(person))
      expect(response.body).to include("Archie Coded")
      expect(response.body.scan(%r{href="/people/\d+"}).size).to eq(1)
    end

    it "links an agency's archived Rolodex card back to the portal organization carrying its code" do
      FmRolodex.create!(fm_id: "00023", data: { "isAgency__c" => "1" })
      organization = create(:organization, filemaker_code: "P2775, 00023")

      get fm_archive_path("00023", table: "rolodexes")

      expect(response.body).to include(organization_path(organization))
    end

    it "links an archived project back to its portal organization" do
      FmProject.create!(fm_id: "P2775")
      organization = create(:organization, filemaker_code: "P2775")

      get fm_archive_path("P2775", table: "projects")

      expect(response.body).to include(organization_path(organization))
    end

    it "links an archived FM organization back to the portal organization carrying its code" do
      FmOrganization.create!(fm_id: "ORG00023")
      organization = create(:organization, filemaker_code: "ORG00023")
      create(:organization, filemaker_code: "P00023")

      get fm_archive_path("ORG00023", table: "organizations")

      expect(response.body).to include(organization_path(organization))
      expect(response.body.scan(%r{href="/organizations/\d+"}).size).to eq(1)
    end

    it "links an archived FM organization back to the portal organizations its projects belong to" do
      FmOrganization.create!(fm_id: "ORG07206")
      FmProject.create!(fm_id: "P2775", data: { "OrgID" => "ORG07206" })
      FmProject.create!(fm_id: "P2776", data: { "OrgID" => "ORG07206" })
      FmProject.create!(fm_id: "P9000", data: { "OrgID" => "ORG09999" })
      via_project = create(:organization, filemaker_code: "P2775")
      via_both = create(:organization, filemaker_code: "P2776, ORG07206")
      create(:organization, filemaker_code: "P9000")

      get fm_archive_path("ORG07206", table: "organizations")

      expect(response.body).to include(organization_path(via_project), organization_path(via_both))
      expect(response.body.scan(%r{href="/organizations/\d+"}).size).to eq(2)
    end

    it "links an archived funding row back to the grant period carrying its code" do
      FmFunding.create!(fm_id: "F1581")
      grant = create(:grant, name: "Annual Fund")
      period = grant.grant_periods.first
      period.update!(filemaker_code: "F1581")

      get fm_archive_path("F1581", table: "fundings")

      expect(response.body).to include(grant_path(grant, anchor: ActionView::RecordIdentifier.dom_id(period)), "Annual Fund")
    end

    it "links an archived project back to the affiliations carrying its code" do
      FmProject.create!(fm_id: "P2775")
      affiliation = create(:affiliation, filemaker_code: "P2775")

      get fm_archive_path("P2775", table: "projects")

      expect(response.body).to include(edit_affiliation_path(affiliation))
    end

    it "links an archived personnel row back to its portal affiliation" do
      FmPersonnel.create!(fm_id: "PS9999")
      affiliation = create(:affiliation, filemaker_code: "PS9999")

      get fm_archive_path("PS9999", table: "personnels")

      expect(response.body).to include(edit_affiliation_path(affiliation))
      expect(response.body).to include(ERB::Util.html_escape("#{affiliation.person.full_name} at #{affiliation.organization.name}"))
    end

    it "links a portal affiliation's comments from the section naming it" do
      FmPersonnel.create!(fm_id: "PS9999")
      affiliation = create(:affiliation, filemaker_code: "PS9999")
      affiliation.comments.create!(topic: "FileMaker import", body: "Left in spring")

      get fm_archive_path("PS9999", table: "personnels")

      link = Nokogiri::HTML(response.body).at_css("a[href$='#comments-section']")
      expect(link.text).to eq("1 comment")
      expect(link["title"]).to eq("FileMaker import: Left in spring")
      expect(link["href"]).to eq(edit_affiliation_path(affiliation, return_to: "fm_archive", origin_id: "PS9999",
                                                                    origin_table: "personnels", anchor: "comments-section"))
    end

    it "leaves the comments link off an affiliation with none" do
      FmPersonnel.create!(fm_id: "PS9999")
      create(:affiliation, filemaker_code: "PS9999")

      get fm_archive_path("PS9999", table: "personnels")

      expect(response.body).not_to include("#comments-section")
    end

    context "with affiliation rows on a rolodex record" do
      let(:affiliation) { create(:affiliation, filemaker_code: "P1, PS1") }
      let(:job_row) { Nokogiri::HTML(response.body).at_xpath("//li[contains(., 'Case Manager')]") }
      let(:facilitator_row) { Nokogiri::HTML(response.body).at_xpath("//li[contains(., 'Leader') and contains(., 'PS1')]") }

      before do
        FmRolodex.create!(fm_id: "00006", data: { "ID" => "00006" })
        FmPeopleToOrganization.create!(fm_id: "R1", data: { "PersonID" => "00006", "OrgID" => "ORG1", "Title" => "Case Manager", "Notes" => "Prefers email" })
        FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "00006", "ProjectID" => "P1", "Role" => "Leader" })
        affiliation.comments.create!(body: "Met her & staff")
        affiliation.comments.create!(body: "Trained")

        get fm_archive_path("00006", table: "rolodexes")
      end

      it "links a row's own FileMaker notes, only where it has some" do
        notes = job_row.at_xpath(".//a[contains(., 'Notes')]")
        expect(notes["href"]).to eq(fm_archive_path("R1", table: "people_to_organizations"))
        expect(notes["title"]).to eq("Prefers email")
        expect(facilitator_row.text).not_to include("Notes")
      end

      it "links the portal affiliation's comments beside the row whose code it carries" do
        comments = facilitator_row.at_css("a[href$='#comments-section']")
        expect(comments.text).to eq("2 comments")
        expect(comments["href"]).to start_with(edit_affiliation_path(affiliation))
        expect(job_row.at_css("a[href$='#comments-section']")).to be_nil
      end
    end

    it "links notes and comments beside a project's related personnel, breaking out of the frame" do
      FmProject.create!(fm_id: "P1")
      FmPersonnel.create!(fm_id: "PS1", data: { "ProjectID" => "P1", "Notes" => "Left & moved" })
      affiliation = create(:affiliation, filemaker_code: "PS1")
      affiliation.comments.create!(body: %q(Moved & "retired"))

      get fm_archive_path("P1", table: "projects")

      links = Nokogiri::HTML(response.body).css("#backlink_fm_personnels a[data-turbo-frame='_top']")
      expect(links.map { |link| link["title"] }).to include("Left & moved", %q(Moved & "retired"))
      expect(links.last["href"]).to include("origin_id=P1", "origin_table=projects")
    end

    it "lists an organization's personnel through its projects, with their notes and comments" do
      FmOrganization.create!(fm_id: "ORG1")
      FmProject.create!(fm_id: "P1", data: { "OrgID" => "ORG1" })
      FmProject.create!(fm_id: "P2", data: { "OrgID" => "ORG1" })
      FmProject.create!(fm_id: "P3", data: { "OrgID" => "ORG2" })
      FmPersonnel.create!(fm_id: "PS1", data: { "ProjectID" => "P1", "Notes" => "Trained in spring" })
      FmPersonnel.create!(fm_id: "PS2", data: { "ProjectID" => "P2" })
      FmPersonnel.create!(fm_id: "PS3", data: { "ProjectID" => "P3" })
      create(:affiliation, filemaker_code: "PS2").comments.create!(body: "Retired")

      get fm_archive_path("ORG1", table: "organizations")

      frame = Nokogiri::HTML(response.body).at_css("#backlink_fm_personnels")
      expect(frame.text).to include("Personnel (2)", "PS1", "PS2", "In the portal as affiliations")
      expect(frame.text).not_to include("PS3")
      expect(frame.css("a").map { |link| link["title"] }).to include("Trained in spring", "Retired")
    end

    it "leaves personnel off an organization with no projects" do
      FmOrganization.create!(fm_id: "ORG1")
      FmPersonnel.create!(fm_id: "PS1", data: { "ProjectID" => "" })

      get fm_archive_path("ORG1", table: "organizations")

      expect(response.body).not_to include("backlink_fm_personnels")
    end

    it "lists the same person's other affiliations and form submissions on a personnel record" do
      FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "00006" })
      FmPersonnel.create!(fm_id: "PS2", data: { "PersonID" => "00006", "Notes" => "Second program" })
      FmPersonnel.create!(fm_id: "PS3", data: { "PersonID" => "00007" })
      FmPeopleToOrganization.create!(fm_id: "R1", data: { "PersonID" => "00006" })
      FmFormSubmission.create!(fm_id: "F1", data: { "PersonnelID" => "PS1" })

      get fm_archive_path("PS1", table: "personnels")

      frames = Nokogiri::HTML(response.body).css("turbo-frame[id^='backlink_']").index_by { |frame| frame["id"] }
      expect(frames["backlink_fm_personnels"].text).to include("Person’s other personnel records (1)", "PS2")
      expect(frames["backlink_fm_personnels"].at_css("a[title='Second program']").text).to include("Notes")
      expect(frames["backlink_fm_people_to_organizations"].text).to include("Person’s other org affiliations (1)", "R1")
      expect(frames["backlink_fm_form_submissions"].text).to include("Form submissions (1)")
    end

    it "lists the same person's other affiliations on a people-to-organizations record" do
      FmPeopleToOrganization.create!(fm_id: "R1", data: { "PersonID" => "00006" })
      FmPeopleToOrganization.create!(fm_id: "R2", data: { "PersonID" => "00006" })
      FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "00006" })

      get fm_archive_path("R1", table: "people_to_organizations")

      frames = Nokogiri::HTML(response.body).css("turbo-frame[id^='backlink_']").index_by { |frame| frame["id"] }
      expect(frames["backlink_fm_people_to_organizations"].text).to include("Person’s other org affiliations (1)", "R2")
      expect(frames["backlink_fm_personnels"].text).to include("Person’s other personnel records (1)", "PS1")
    end

    it "lists no related affiliations for a row naming no person" do
      FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "" })
      FmPersonnel.create!(fm_id: "PS2", data: { "PersonID" => "" })

      get fm_archive_path("PS1", table: "personnels")

      expect(response.body).not_to include("Related Records")
    end

    it "links a form submission's PersonnelID to its personnel record" do
      FmPersonnel.create!(fm_id: "PS1")
      FmFormSubmission.create!(fm_id: "F1", data: { "PersonnelID" => "PS1" })

      get fm_archive_path("F1", table: "form_submissions")

      expect(response.body).to include(fm_archive_path("PS1", table: "personnels"))
    end

    it "links an archived payment back to its portal payment" do
      FmPayment.create!(fm_id: "D29186")
      person = create(:person)
      payment = create(:payment, person:, amount_cents: 15_000, filemaker_code: "D29186")

      get fm_archive_path("D29186", table: "payments")

      expect(response.body).to include(payment_path(payment))
      expect(response.body).to include("$150 from #{ERB::Util.html_escape(person.name)}")
    end

    it "links an archived workshop back to its portal workshop" do
      FmWorkshop.create!(fm_id: "W0123")
      workshop = create(:workshop, filemaker_code: "W0123")

      get fm_archive_path("W0123", table: "workshops")

      expect(response.body).to include(workshop_path(workshop))
      expect(response.body).to include(ERB::Util.html_escape(workshop.title))
    end

    it "links an archived address back to the person holding it" do
      FmAddress.create!(fm_id: "123")
      person = create(:person)
      create(:address, addressable: person, street_address: "1 Main St", filemaker_code: "123")

      get fm_archive_path("123", table: "addresses")

      expect(response.body).to include(person_path(person))
      expect(response.body).to include(ERB::Util.html_escape("#{person.name}: 1 Main St"))
    end

    it "links an archived phone number back to the person holding it" do
      FmPhoneNumber.create!(fm_id: "456")
      person = create(:person)
      person.contact_methods.create!(kind: "phone", value: "555-0100", filemaker_code: "456")

      get fm_archive_path("456", table: "phone_numbers")

      expect(response.body).to include(person_path(person))
      expect(response.body).to include(ERB::Util.html_escape("#{person.name}: 555-0100"))
    end

    it "omits the portal section when nothing carries the code" do
      FmRolodex.create!(fm_id: "00006")

      get fm_archive_path("00006", table: "rolodexes")

      expect(response.body).not_to include("In the portal")
    end
  end

  describe "GET /fm_archives/:id as a non-admin" do
    it "is not allowed" do
      FmRolodex.create!(fm_id: "00006")
      sign_in create(:user)

      get fm_archive_path("00006", table: "rolodexes")

      expect(response).to redirect_to(root_path)
    end
  end

  describe "GET /fm_archives" do
    let!(:funding) { FmFunding.create!(fm_id: "FND1", data: { "RecordID" => "FND1" }) }

    before { sign_in admin }

    it "lists funding records at the table name a funding record's back link uses" do
      get fm_archives_path(table: FmFunding.table_name.delete_prefix("fm_"))

      expect(response.body).to include(fm_archive_path("FND1", table: "fundings"))
    end

    it "renders each group with its tables" do
      get fm_archives_path

      expect(response).to have_http_status(:ok)
      FmArchivesController::TABLE_GROUPS.each do |group|
        expect(response.body).to include(CGI.escapeHTML(group[:label]))
      end
      expect(response.body).to include("People to organizations")
    end

    it "lists each record by name" do
      FmRolodex.create!(fm_id: "ROL1", data: { "FirstName" => "Archie", "LastName" => "Coded" })

      get fm_archives_path(table: "rolodexes")

      expect(response.body).to include("Archie Coded")
    end

    it "lists each record's key to the right of its name" do
      FmRolodex.create!(fm_id: "ROL1", data: { "FirstName" => "Archie", "LastName" => "Coded" })

      get fm_archives_path(table: "rolodexes")

      expect(response.body).to match(%r{>ROL1</a>\s*</td>\s*<td[^>]*>Archie Coded</td>\s*<td[^>]*>ID</td>})
    end

    it "marks the selected table as the current page" do
      get fm_archives_path(table: "rolodexes")

      expect(response).to have_http_status(:ok)
      expect(response.body).to match(/aria-current="page"[^>]*>Rolodex</)
    end
  end

  describe "table references" do
    let(:tables) { FmArchivesController::TABLES }
    let(:models) { tables.values.pluck(:model) }

    it "keys every archive table by its database table name" do
      expect(tables.keys.map { |key| "fm_#{key}" }).to eq(models.map(&:table_name))
    end

    it "resolves every related-records and link target to an archive table" do
      table_names = models.map(&:table_name)
      targets = models.flat_map do |model|
        related = model.const_defined?(:HAS_MANY, false) ? model::HAS_MANY.keys : []
        links = %i[FM_LINKS CONTEXT_LINK_MAP PREFIX_LINK_MAP].flat_map { |c| model.const_defined?(c, false) ? model.const_get(c).values : [] }
        (related + links).compact.map { |target| [ model.name, target ] }
      end

      expect(targets.reject { |_, target| table_names.include?(target) }).to be_empty
    end

    it "lists every archive table in exactly one group" do
      grouped = FmArchivesController::TABLE_GROUPS.flat_map { |group| group[:tables] }

      expect(grouped).to match_array(tables.keys)
    end
  end
end
