classdef KgsaveEmbeddedInLinkTest < matlab.unittest.TestCase
% KgsaveEmbeddedInLinkTest - kgsave keeps an object embedded in a link property, and never writes a library instance
%
%   Some KG documents embed an object in a property openMINDS defines as a
%   link: a WebResource with a ContentType that has only a name in format.
%   kgsave writes the object back embedded. A new instance that matches a
%   library instance, such as the content type text/markdown, is linked by
%   its openMINDS IRI and is not written. The KG clients are mocks.

    properties (Constant)
        WebResourceIri = "https://kg.ebrains.eu/api/instances/f1b2c3d4-0000-4000-8000-000000000001"
        ContentTypeIri = "https://kg.ebrains.eu/api/instances/f1b2c3d4-0000-4000-8000-000000000002"
        DatasetVersionIri = "https://kg.ebrains.eu/api/instances/f1b2c3d4-0000-4000-8000-000000000003"
        OrganizationIri = "https://kg.ebrains.eu/api/instances/f1b2c3d4-0000-4000-8000-000000000004"
        ContentTypeOpenMindsIri = "https://openminds.om-i.org/instances/contentTypes/text_markdown"
        AtlasIri = "https://kg.ebrains.eu/api/instances/f1b2c3d4-0000-4000-8000-000000000005"
        DoiIri = "https://kg.ebrains.eu/api/instances/f1b2c3d4-0000-4000-8000-000000000006"
        AtlasVersionOpenMindsIri = "https://openminds.om-i.org/instances/brainAtlasVersion/AMBA_CCFv3-2015"
        AtlasOpenMindsIri = "https://openminds.om-i.org/instances/brainAtlas/AMBA"
        LicenseOpenMindsIri = "https://openminds.om-i.org/instances/licenses/CC-BY-4.0"
        OtherWebResourceIri = "https://kg.ebrains.eu/api/instances/f1b2c3d4-0000-4000-8000-000000000007"
        PersonIri = "https://kg.ebrains.eu/api/instances/f1b2c3d4-0000-4000-8000-000000000008"
        PropertyPrefix = "https___openminds_om_i_org_props_"
    end

    properties
        MockClient omkg.test.helper.mock.KGIntancesAPIMockClient
        QueryClient omkg.test.helper.mock.KGQueriesMockClient
    end

    properties (TestParameter)
        NewInstanceSaveMode = {"match", "create"}
        DryRun = {false, true}
    end

    methods (TestClassSetup)
        function setupEnvironment(testCase)
            testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
        end
    end

    methods (TestMethodSetup)
        function isolate(testCase)
            import matlab.unittest.fixtures.TemporaryFolderFixture
            testCase.applyFixture(omkg.test.fixtures.PreferencesFixture());
            tempFolder = testCase.applyFixture(TemporaryFolderFixture);
            omkg.internal.ControlledInstanceCache.instance( ...
                'Reset', true, 'File', fullfile(tempFolder.Folder, "cache.json"));
            testCase.addTeardown(@() omkg.internal.ControlledInstanceCache.instance('Reset', true));
            omkg.internal.ReadValueRecord.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.ReadValueRecord.instance(Reset=true));
            omkg.internal.EmbeddedObjectRecord.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.EmbeddedObjectRecord.instance(Reset=true));
            omkg.internal.DroppedValueLog.instance(Reset=true);
            testCase.addTeardown(@() omkg.internal.DroppedValueLog.instance(Reset=true));

            testCase.MockClient = omkg.test.helper.mock.KGIntancesAPIMockClient();
            testCase.QueryClient = omkg.test.helper.mock.KGQueriesMockClient();
        end
    end

    methods (Test) % An object embedded in a link property
        function testUneditedInstanceIsNotSent(testCase, NewInstanceSaveMode, DryRun)
            webResource = testCase.pullWebResource();
            testCase.assertEqual(webResource.format.name, "text/markdown")
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ContentTypeIri));

            [~, log] = testCase.save(webResource, ...
                NewInstanceSaveMode=NewInstanceSaveMode, DryRun=DryRun);

            testCase.verifyNothingWritten()
            testCase.verifyEmpty(testCase.QueryClient.Queries, ...
                'An embedded object must not be matched on its own')
            testCase.verifyEqual(log.Action, "unchanged")
            testCase.verifyEqual(log.Type, "WebResource")
        end

        function testEditOfAnotherPropertyLeavesTheObjectOut(testCase)
            webResource = testCase.pullWebResource();
            webResource.contentDescription = "A readme";

            testCase.save(webResource);

            payload = testCase.lastPayload('updateInstance');
            testCase.verifyTrue(isfield(payload, testCase.PropertyPrefix + "contentDescription"))
            testCase.verifyFalse(isfield(payload, testCase.PropertyPrefix + "format"))
        end

        function testEditedObjectIsSentEmbedded(testCase)
            webResource = testCase.pullWebResource();
            webResource.format.name = "text/plain";

            testCase.save(webResource);

            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), 0)
            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 1)
            payload = testCase.lastPayload('updateInstance');
            testCase.verifyEmbeddedContentType(payload, "text/plain")
        end

        function testDryRunPayloadIsThePayloadSent(testCase)
            webResource = testCase.pullWebResource();
            webResource.format.name = "text/plain";

            [~, dryRunLog] = testCase.save(webResource, DryRun=true);
            [~, log] = testCase.save(webResource);

            testCase.verifyEqual(dryRunLog, log)
            testCase.verifyEqual(log.Payload, ...
                string(testCase.MockClient.getLastCallFor('updateInstance').args{2}))
        end

        function testReplaceKeepsTheObjectEmbedded(testCase)
            webResource = testCase.pullWebResource();
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ContentTypeIri));

            testCase.save(webResource, SaveMode="Replace");

            testCase.verifyEqual(testCase.MockClient.getCallCount('replaceInstance'), 1)
            testCase.verifyEmbeddedContentType(testCase.lastPayload('replaceInstance'), "text/markdown")
        end

        function testSavingOnlyTheObjectWarns(testCase, DryRun)
            webResource = testCase.pullWebResource();
            webResource.format.name = "text/plain";

            [~, log] = testCase.verifyWarning( ...
                @() testCase.save(webResource.format, DryRun=DryRun), ...
                'OMKG:kgsave:EmbeddedObjectNotSaved');

            testCase.verifyNothingWritten()
            testCase.verifyEqual(height(log), 0)
        end

        function testObjectSavedWithItsParentDoesNotWarn(testCase)
            % A collection hands the store the linked instances of its
            % nodes as nodes of their own.
            webResource = testCase.pullWebResource();

            [~, log] = testCase.verifyWarningFree( ...
                @() testCase.save({webResource.format, webResource}));

            testCase.verifyNothingWritten()
            testCase.verifyEqual(log.Type, "WebResource")
        end

        function testAssignedInstanceIsLinked(testCase)
            webResource = testCase.pullWebResource();
            webResource.format = openminds.core.data.ContentType('name', "text/x-new");

            testCase.save(webResource, NewInstanceSaveMode="create");

            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), 1)
            format = testCase.lastPayload('updateInstance').(testCase.PropertyPrefix + "format");
            testCase.verifyEqual(string(format.x_id), string(webResource.format.id))
        end

        function testObjectAssignedToAnotherInstanceIsLinkedThere(testCase)
            webResource = testCase.pullWebResource();
            object = webResource.format;
            other = openminds.core.miscellaneous.WebResource( ...
                'IRI', "https://example.org/other.md", 'format', object);

            [~, log] = testCase.save({other, webResource}, NewInstanceSaveMode="create");

            testCase.verifyEqual(log.Type, ["ContentType"; "WebResource"; "WebResource"])
            testCase.verifyEqual(log.Action, ["create"; "create"; "unchanged"])
            format = testCase.lastPayload('createNewInstanceWithId').(testCase.PropertyPrefix + "format");
            testCase.verifyEqual(string(format.x_id), log.Identifier(1))
            testCase.verifyEqual(string(other.format.id), log.Identifier(1))
            testCase.verifyEqual(other.format.name, "text/markdown")
            testCase.verifyTrue(startsWith(webResource.format.id, "_:"), ...
                'The object in the instance it was read from must stay embedded')

            % Also in a later save
            [~, log] = testCase.save(webResource);
            testCase.verifyEqual(log.Action, "unchanged")
        end

        function testObjectAssignedToOneOfTwoCopiesOfAnInstanceIsLinked(testCase)
            % Two objects with the same KG identifier: an instance pulled twice
            webResource = testCase.pullWebResource();
            testCase.MockClient.setInstanceResponse(testCase.createWebResourceKgNode( ...
                testCase.OtherWebResourceIri, "https://example.org/other.md"));
            first = kgpull(testCase.OtherWebResourceIri, Client=testCase.MockClient);
            second = kgpull(testCase.OtherWebResourceIri, Client=testCase.MockClient);
            testCase.assumeFalse(first == second, 'Each pull is expected to give a new object')
            first.format = webResource.format;

            [~, log] = testCase.save({first, second}, NewInstanceSaveMode="create");

            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), 1)
            testCase.verifyEqual(log.Type(1), "ContentType")
            format = testCase.lastPayload('updateInstance').(testCase.PropertyPrefix + "format");
            testCase.verifyEqual(string(format.x_id), log.Identifier(1))
        end

        function testObjectOutOfPlaceIsNotSerializedAsALink(testCase)
            webResource = testCase.pullWebResource();
            other = openminds.core.miscellaneous.WebResource( ...
                'IRI', "https://example.org/other.md", 'format', webResource.format);

            testCase.verifyError( ...
                @() other.serialize("Serializer", omkg.internal.KGSerializer()), ...
                'OMKG:kgsave:EmbeddedObjectOutOfPlace')
        end

        function testObjectAssignedInTwoSavesIsCreatedOnce(testCase, DryRun)
            datasetVersion = testCase.pullDatasetVersionWithEmbeddedAuthor();
            authors = omkg.internal.listChildren(datasetVersion, "author");
            person = authors{1};
            first = openminds.core.products.DatasetVersion('shortName', "first", 'author', person);
            second = openminds.core.products.DatasetVersion('shortName', "second", 'author', person);

            [~, firstLog] = testCase.save(first, NewInstanceSaveMode="create");
            [~, secondLog] = testCase.save(second, NewInstanceSaveMode="create", DryRun=DryRun);

            testCase.verifyEqual(firstLog.Action, ["create"; "create"])
            testCase.verifyEqual(secondLog.Action, ["unchanged"; "create"], ...
                'The second save should use the person the first save created')
            testCase.verifyEqual(secondLog.Identifier(1), firstLog.Identifier(1))
            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), ...
                2 + double(~DryRun))
            payload = jsondecode(secondLog.Payload(2));
            link = payload.(testCase.PropertyPrefix + "author");
            testCase.verifyEqual(string(link.x_id), firstLog.Identifier(1))
        end

        function testEditAfterTheFirstSaveUpdatesTheCopy(testCase)
            datasetVersion = testCase.pullDatasetVersionWithEmbeddedAuthor();
            authors = omkg.internal.listChildren(datasetVersion, "author");
            person = authors{1};
            first = openminds.core.products.DatasetVersion('shortName', "first", 'author', person);
            [~, firstLog] = testCase.save(first, NewInstanceSaveMode="create");

            person.familyName = "Doe";
            second = openminds.core.products.DatasetVersion('shortName', "second", 'author', person);
            [~, log] = testCase.save(second, NewInstanceSaveMode="create");

            testCase.verifyEqual(log.Action, ["update"; "create"])
            testCase.verifyEqual(log.Identifier(1), firstLog.Identifier(1))
            payload = testCase.lastPayload('updateInstance');
            testCase.verifyEqual(setdiff(string(fieldnames(payload)), "x_type"), ...
                testCase.PropertyPrefix + "familyName", 'Only the edited property should be sent')
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "familyName")), "Doe")
        end

        function testEditOfTheCopyIsKept(testCase)
            % After the first save, the property holds the copy, and an
            % edit made there must not be replaced by the object's value
            datasetVersion = testCase.pullDatasetVersionWithEmbeddedAuthor();
            authors = omkg.internal.listChildren(datasetVersion, "author");
            person = authors{1};
            person.familyName = "Doe";
            first = openminds.core.products.DatasetVersion('shortName', "first", 'author', person);
            testCase.save(first, NewInstanceSaveMode="create");
            linked = omkg.internal.listChildren(first, "author");
            copy = linked{1};

            copy.familyName = "Smith";
            person.givenName = "Janet";
            second = openminds.core.products.DatasetVersion('shortName', "second", 'author', person);
            [~, log] = testCase.save(second, NewInstanceSaveMode="create");

            testCase.verifyEqual(copy.familyName, "Smith")
            testCase.verifyEqual(copy.givenName, "Janet")
            testCase.verifyEqual(log.Action(1), "update")
            payload = testCase.lastPayload('updateInstance');
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "familyName")), "Smith")
            testCase.verifyEqual(string(payload.(testCase.PropertyPrefix + "givenName")), "Janet")
        end

        function testDryRunLeavesTheCopyAsItWas(testCase)
            datasetVersion = testCase.pullDatasetVersionWithEmbeddedAuthor();
            authors = omkg.internal.listChildren(datasetVersion, "author");
            person = authors{1};
            first = openminds.core.products.DatasetVersion('shortName', "first", 'author', person);
            testCase.save(first, NewInstanceSaveMode="create");
            linked = omkg.internal.listChildren(first, "author");
            copy = linked{1};
            testCase.assumeFalse(copy == person, 'The first save should link a copy')

            person.familyName = "Doe";
            second = openminds.core.products.DatasetVersion('shortName', "second", 'author', person);
            [~, log] = testCase.save(second, NewInstanceSaveMode="create", DryRun=true);

            testCase.verifyEqual(log.Action, ["update"; "create"])
            testCase.verifyEmpty(copy.familyName)
            linked = omkg.internal.listChildren(second, "author");
            testCase.verifyTrue(linked{1} == person)
        end

        function testObjectSavedThroughItsCopyDoesNotWarn(testCase)
            webResource = testCase.pullWebResource();
            other = openminds.core.miscellaneous.WebResource( ...
                'IRI', "https://example.org/other.md", 'format', webResource.format);

            [~, log] = testCase.verifyWarningFree(@() testCase.save( ...
                {other, webResource.format}, NewInstanceSaveMode="create"));

            testCase.verifyEqual(log.Type, ["ContentType"; "WebResource"])
        end

        function testDryRunLeavesAnAssignedObjectInPlace(testCase)
            webResource = testCase.pullWebResource();
            other = openminds.core.miscellaneous.WebResource( ...
                'IRI', "https://example.org/other.md", 'format', webResource.format);

            [~, log] = testCase.save(other, NewInstanceSaveMode="create", DryRun=true);

            testCase.verifyNothingWritten()
            testCase.verifyEqual(log.Type, ["ContentType"; "WebResource"])
            testCase.verifyTrue(other.format == webResource.format)
        end

        function testReplaceChecksAnAssignedObject(testCase)
            % Linked, the object can match a KG instance as any new one can
            webResource = testCase.pullWebResource();
            other = openminds.core.miscellaneous.WebResource( ...
                'IRI', "https://example.org/other.md", 'format', webResource.format);
            other.id = testCase.DatasetVersionIri;
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ContentTypeIri));
            node = testCase.createContentTypeKgNode();
            node.http___schema_org_identifier = {char(testCase.ContentTypeIri)};
            testCase.MockClient.setInstanceResponse(node);

            testCase.verifyError(@() testCase.save(other, SaveMode="Replace"), ...
                'OMKG:KGMetadataStore:ReplaceOnMatchedInstance')

            testCase.verifyNothingWritten()
        end

        function testObjectHasAnOrdinaryBlankNodeIdentifier(testCase)
            webResource = testCase.pullWebResource();
            testCase.verifyMatches(webResource.format.id, "^_:[0-9a-fA-F-]{36}$")
        end

        function testEmbeddedControlledTermIsKept(testCase)
            node = struct();
            node.x_id = testCase.WebResourceIri;
            node.x_type = {'https://openminds.om-i.org/types/SubjectState'};
            term = struct();
            term.x_type = {'https://openminds.om-i.org/types/AgeCategory'};
            term.(testCase.PropertyPrefix + "name") = 'adult';
            node.(testCase.PropertyPrefix + "ageCategory") = term;
            testCase.MockClient.setInstanceResponse(node);
            state = kgpull(testCase.WebResourceIri, Client=testCase.MockClient);
            testCase.assertEqual(state.ageCategory.name, "adult")

            [~, log] = testCase.save(state);

            testCase.verifyNothingWritten()
            testCase.verifyEqual(log.Action, "unchanged")
        end

        function testLinkToATermTheLibraryLacksIsNotRecorded(testCase)
            node = struct();
            node.x_id = testCase.DatasetVersionIri;
            node.x_type = {'https://openminds.om-i.org/types/Subject'};
            node.(testCase.PropertyPrefix + "lookupLabel") = 'sub-01';
            node.(testCase.PropertyPrefix + "species") = struct('x_id', ...
                'https://openminds.om-i.org/instances/species/notInTheLocalLibrary');
            testCase.MockClient.setInstanceResponse(node);

            subject = kgpull(testCase.DatasetVersionIri, Client=testCase.MockClient);

            species = omkg.internal.listChildren(subject, "species");
            testCase.assertNumElements(species, 1)
            testCase.verifyFalse( ...
                omkg.internal.EmbeddedObjectRecord.instance().isRecorded(species{1}))
        end

        function testObjectNextToALinkInAMixedTypeList(testCase)
            % The first author is embedded, the second is a link
            datasetVersion = testCase.pullDatasetVersionWithEmbeddedAuthor();

            [~, log] = testCase.save(datasetVersion);
            testCase.verifyEqual(log.Action, "unchanged")
            testCase.verifyNothingWritten()

            person = datasetVersion.author(1);
            person.givenName = "Janet";
            testCase.save(datasetVersion);

            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), 0)
            authors = testCase.lastPayload('updateInstance').(testCase.PropertyPrefix + "author");
            testCase.assertClass(authors, 'cell')
            testCase.verifyFalse(isfield(authors{1}, 'x_id'))
            testCase.verifyEqual(string(authors{1}.(testCase.PropertyPrefix + "givenName")), "Janet")
            testCase.verifyEqual(string(authors{2}.x_id), testCase.OrganizationIri)
        end
    end

    methods (Test) % Library instances
        function testMatchedLibraryInstanceIsLoggedAndNotWritten(testCase)
            contentType = openminds.core.data.ContentType('name', "text/markdown");
            testCase.returnLibraryContentTypeOnMatch()

            [~, log] = testCase.verifyWarningFree(@() testCase.save(contentType), ...
                'A match that loses no value must not warn');

            testCase.verifyNothingWritten()
            testCase.verifyEqual(log.Action, "library")
            testCase.verifyEqual(log.Type, "ContentType")
            testCase.verifyEqual(log.Identifier, testCase.ContentTypeOpenMindsIri)
            testCase.verifyTrue(log.Matched)
            testCase.verifyEqual(log.Payload, "")
            testCase.verifyEqual(string(contentType.id), testCase.ContentTypeOpenMindsIri)
        end

        function testValuesTheLibraryInstanceLacksGiveAWarning(testCase, DryRun)
            contentType = openminds.core.data.ContentType('name', "text/markdown", ...
                'description', "My own description", 'fileExtension', ".md");
            testCase.returnLibraryContentTypeOnMatch()

            lastwarn("")
            testCase.save(contentType, DryRun=DryRun);

            [message, identifier] = lastwarn();
            testCase.verifyEqual(identifier, 'OMKG:kgsave:LibraryMatchDropsValues')
            testCase.verifyTrue(contains(message, "not saved: description."), ...
                'Only the description is lost: the library instance has the file extension')
        end

        function testValuesTheLibraryInstanceHoldsGiveNoWarning(testCase)
            contentType = openminds.core.data.ContentType('name', "text/markdown", ...
                'fileExtension', ".md", 'synonym', "Markdown");
            testCase.returnLibraryContentTypeOnMatch()

            testCase.verifyWarningFree(@() testCase.save(contentType))
        end

        function testDryRunLinksToTheLibraryInstance(testCase)
            webResource = testCase.createWebResourceWithNewContentType();
            originalIds = [string(webResource.id), string(webResource.format.id)];
            testCase.returnLibraryContentTypeOnMatch()
            [ids, dryRunLog] = testCase.save(webResource, DryRun=true);

            testCase.verifyNothingWritten()
            testCase.verifyEqual(ids, originalIds(1))
            testCase.verifyEqual([string(webResource.id), string(webResource.format.id)], ...
                originalIds, 'A dry run must leave the identifiers as they were')

            testCase.returnLibraryContentTypeOnMatch()
            [~, log] = testCase.save(webResource);
            testCase.verifyEqual(dryRunLog, log)
            testCase.verifyEqual(log.Action, ["library"; "create"])
        end

        function testFailedDryRunRestoresTheIdentifiers(testCase)
            webResource = testCase.createWebResourceWithNewContentType();
            originalId = string(webResource.format.id);
            testCase.returnLibraryContentTypeOnMatch()
            % The WebResource itself matches two instances
            testCase.QueryClient.addQueryResponse(struct('x_id', ...
                {testCase.WebResourceIri, testCase.DatasetVersionIri}));

            testCase.verifyError(@() testCase.save(webResource, DryRun=true), ...
                'OMKG:kgsave:SaveFailed')

            testCase.verifyEqual(string(webResource.format.id), originalId)
        end

        function testLinkToAMatchedLibraryInstance(testCase)
            webResource = testCase.createWebResourceWithNewContentType();
            testCase.returnLibraryContentTypeOnMatch()

            testCase.save(webResource);

            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 0)
            testCase.verifyEqual(testCase.MockClient.getCallCount('createNewInstanceWithId'), 1)
            payload = testCase.lastPayload('createNewInstanceWithId');
            format = payload.(testCase.PropertyPrefix + "format");
            testCase.verifyEqual(string(format.x_id), testCase.ContentTypeOpenMindsIri)
        end

        function testReplaceIsAllowedOnAMatchedLibraryInstance(testCase)
            webResource = testCase.createWebResourceWithNewContentType();
            webResource.id = testCase.WebResourceIri;
            testCase.returnLibraryContentTypeOnMatch()

            testCase.save(webResource, SaveMode="Replace");

            testCase.verifyEqual(testCase.MockClient.getCallCount('replaceInstance'), 1)
            uuid = string(testCase.MockClient.getLastCallFor('replaceInstance').args{1});
            testCase.verifyEqual(uuid, omkg.internal.util.getIdentifierUUID(testCase.WebResourceIri))
        end

        function testLinkedInstancesOfAMatchAreNotSaved(testCase, DryRun)
            atlasVersion = testCase.createAtlasVersionWithNewAuthor();
            testCase.returnAtlasOnMatch("BrainAtlasVersion", testCase.AtlasVersionOpenMindsIri)

            [~, log] = testCase.save(atlasVersion, DryRun=DryRun);

            testCase.verifyNothingWritten()
            testCase.verifyNumElements(testCase.QueryClient.Queries, 1, ...
                'The author must not be looked for')
            testCase.verifyEqual(log.Action, "library")
            testCase.verifyEqual(log.Type, "BrainAtlasVersion")
        end

        function testLinkedInstancesAreSavedWithoutAMatch(testCase)
            atlasVersion = testCase.createAtlasVersionWithNewAuthor();

            [~, log] = testCase.save(atlasVersion);

            testCase.verifyEqual(log.Type, ["Person"; "BrainAtlasVersion"])
            testCase.verifyEqual(log.Action, ["create"; "create"])
            testCase.verifyNumElements(testCase.QueryClient.Queries, 2, ...
                'Each instance must be looked for once')
        end

        function testReplaceIgnoresWhatOnlyAMatchLinksTo(testCase)
            atlasVersion = testCase.createAtlasVersionWithNewAuthor();
            testCase.returnAtlasOnMatch("BrainAtlasVersion", testCase.AtlasVersionOpenMindsIri)
            % Would match the author
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.OrganizationIri));

            [~, log] = testCase.save(atlasVersion, SaveMode="Replace");

            testCase.verifyNothingWritten()
            testCase.verifyEqual(log.Action, "library")
        end

        function testMatchOnALinkedInstanceDoesNotSaveIt(testCase, DryRun)
            % A BrainAtlas is identified by its digital identifier, a link
            atlas = testCase.createAtlasWithNewDoi();
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.DoiIri));
            testCase.returnAtlasOnMatch("BrainAtlas", testCase.AtlasOpenMindsIri)

            [~, log] = testCase.save(atlas, DryRun=DryRun);

            testCase.verifyNothingWritten()
            testCase.verifyEqual(log.Action, "library")
            testCase.verifyEqual(log.Type, "BrainAtlas")
            testCase.assertNumElements(testCase.QueryClient.Queries, 2)
            testCase.verifyTrue(contains(testCase.QueryClient.Queries(2), testCase.DoiIri))
        end

        function testNoMatchOnALinkedInstanceCreatesBoth(testCase)
            [~, log] = testCase.save(testCase.createAtlasWithNewDoi());

            testCase.verifyEqual(log.Type, ["DOI"; "BrainAtlas"])
            testCase.verifyEqual(log.Action, ["create"; "create"])
        end

        function testMatchThatIsNoLibraryInstanceIsUpdated(testCase)
            % A content type of its own in the KG, without an openMINDS IRI
            contentType = openminds.core.data.ContentType('name', "text/x-own");
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ContentTypeIri));
            node = testCase.createContentTypeKgNode();
            node.http___schema_org_identifier = {char(testCase.ContentTypeIri)};
            testCase.MockClient.setInstanceResponse(node);

            id = testCase.save(contentType);

            testCase.verifyEqual(id, testCase.ContentTypeIri)
            testCase.verifyEqual(testCase.MockClient.getCallCount('updateInstance'), 1)
        end

        function testMatchOnALibraryInstanceWithASlashIsRefused(testCase, DryRun)
            % The KG does not escape "/" in instance names, so the IRI
            % cannot be split into a type and a name
            contentType = openminds.core.data.ContentType('name', "application/x-test");
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ContentTypeIri));
            node = testCase.createContentTypeKgNode();
            node.http___schema_org_identifier = {char(testCase.ContentTypeIri); ...
                'https://openminds.om-i.org/instances/contentTypes/application/x-test'};
            testCase.MockClient.setInstanceResponse(node);

            testCase.verifySaveErrorCause(@() testCase.save(contentType, DryRun=DryRun), ...
                "OMKG:kgsave:UnsupportedLibraryInstance")
            testCase.verifyNothingWritten()
        end

        function testMatchThatCannotBeCheckedIsRefused(testCase)
            % The query lists the instance, but no stage returns the node
            contentType = openminds.core.data.ContentType('name', "text/x-unread");
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ContentTypeIri));

            testCase.verifySaveErrorCause(@() testCase.save(contentType), ...
                "OMKG:kgsave:LibraryCheckFailed")
            testCase.verifyNothingWritten()
        end

        function testCacheIsNotAskedForATypeWithoutLibraryInstances(testCase)
            % The cache maps KG IRIs of library instances of any type
            omkg.internal.ControlledInstanceCache.instance().record( ...
                testCase.PersonIri, testCase.LicenseOpenMindsIri)
            person = openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe");
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.PersonIri));

            [id, log] = testCase.save(person);

            testCase.verifyEqual(id, testCase.PersonIri)
            testCase.verifyNotEqual(log.Action, "library")
        end

        function testDryRunMatchesAsTheSaveDoesThroughANewLink(testCase)
            % The hardware system has no identifying value, so it is
            % created; the second environment then matches the first
            hardware = openminds.computation.HardwareSystem('description', "A workstation");
            first = openminds.computation.Environment('name', "env", 'hardware', hardware);
            second = openminds.computation.Environment('name', "env", 'hardware', hardware);

            [~, dryRunLog] = testCase.save({first, second}, DryRun=true);
            [~, log] = testCase.save({first, second});

            testCase.verifyEqual(dryRunLog.Action(1:2), log.Action(1:2))
            testCase.verifyEqual(sum(dryRunLog.Action == "create"), sum(log.Action == "create"))
            testCase.verifyEqual(sum(log.Action == "create"), 2)
        end

        function testLibraryInstanceThatIsNoControlledTermIsNotWritten(testCase, NewInstanceSaveMode)
            license = openminds.instanceFromIRI(testCase.LicenseOpenMindsIri);
            datasetVersion = openminds.core.products.DatasetVersion( ...
                'shortName', "test", 'license', license);
            datasetVersion.id = testCase.DatasetVersionIri;

            [~, log] = testCase.save(datasetVersion, NewInstanceSaveMode=NewInstanceSaveMode);

            testCase.verifyEmpty(testCase.QueryClient.Queries)
            testCase.verifyEqual(log.Type, "DatasetVersion")
            payload = testCase.lastPayload('updateInstance');
            link = payload.(testCase.PropertyPrefix + "license");
            testCase.verifyEqual(string(link.x_id), testCase.LicenseOpenMindsIri)
        end
    end

    methods (Access = private)
        function [ids, log] = save(testCase, instances, options)
            arguments
                testCase
                instances
                options.SaveMode = "Update"
                options.NewInstanceSaveMode = "match"
                options.DryRun = false
            end
            nvPairs = namedargs2cell(options);
            [ids, log] = kgsave(instances, nvPairs{:}, Client=testCase.MockClient, ...
                QueryClient=testCase.QueryClient, Verbose=false);
        end

        function webResource = pullWebResource(testCase)
            node = struct();
            node.x_id = testCase.WebResourceIri;
            node.x_type = {'https://openminds.om-i.org/types/WebResource'};
            node.(testCase.PropertyPrefix + "IRI") = 'https://example.org/readme.md';
            format = struct();
            format.x_type = {'https://openminds.om-i.org/types/ContentType'};
            format.(testCase.PropertyPrefix + "name") = 'text/markdown';
            node.(testCase.PropertyPrefix + "format") = format;
            testCase.MockClient.setInstanceResponse(node);
            webResource = kgpull(testCase.WebResourceIri, Client=testCase.MockClient);
        end

        function datasetVersion = pullDatasetVersionWithEmbeddedAuthor(testCase)
            person = struct();
            person.x_type = {'https://openminds.om-i.org/types/Person'};
            person.(testCase.PropertyPrefix + "givenName") = 'Jane';
            node = struct();
            node.x_id = testCase.DatasetVersionIri;
            node.x_type = {'https://openminds.om-i.org/types/DatasetVersion'};
            node.(testCase.PropertyPrefix + "shortName") = 'Test dataset';
            node.(testCase.PropertyPrefix + "author") = ...
                {person; struct('x_id', testCase.OrganizationIri)};
            testCase.MockClient.setInstanceResponse(node);
            datasetVersion = kgpull(testCase.DatasetVersionIri, Client=testCase.MockClient);
        end

        function node = createWebResourceKgNode(testCase, kgIri, iri)
            node = struct();
            node.x_id = char(kgIri);
            node.x_type = {'https://openminds.om-i.org/types/WebResource'};
            node.(testCase.PropertyPrefix + "IRI") = char(iri);
        end

        function verifySaveErrorCause(testCase, saveFunction, causeIdentifier)
            try
                saveFunction();
                testCase.verifyFail("kgsave did not error.")
            catch ME
                identifiers = string(ME.identifier);
                for i = 1:numel(ME.cause)
                    identifiers(end+1) = string(ME.cause{i}.identifier); %#ok<AGROW>
                end
                testCase.verifyTrue(ismember(causeIdentifier, identifiers), ...
                    sprintf('Expected %s, got %s', causeIdentifier, strjoin(identifiers, ", ")))
            end
        end

        function webResource = createWebResourceWithNewContentType(~)
            webResource = openminds.core.miscellaneous.WebResource( ...
                'IRI', "https://example.org/readme.md", ...
                'format', openminds.core.data.ContentType('name', "text/markdown"));
        end

        function atlasVersion = createAtlasVersionWithNewAuthor(~)
            atlasVersion = openminds.sands.atlas.BrainAtlasVersion( ...
                'shortName', "AMBA", 'versionIdentifier', "CCFv3-2015", ...
                'author', openminds.core.actors.Person('givenName', "Jane", 'familyName', "Doe"));
        end

        function atlas = createAtlasWithNewDoi(~)
            atlas = openminds.sands.atlas.BrainAtlas('shortName', "AMBA", ...
                'digitalIdentifier', openminds.core.digitalidentifier.DOI( ...
                'identifier', "https://doi.org/10.1234/atlas"));
        end

        function returnAtlasOnMatch(testCase, typeName, openMindsIri)
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.AtlasIri));
            node = struct();
            node.x_id = testCase.AtlasIri;
            node.x_type = {char("https://openminds.om-i.org/types/" + typeName)};
            node.http___schema_org_identifier = {char(testCase.AtlasIri); char(openMindsIri)};
            testCase.MockClient.setInstanceResponse(node);
        end

        function returnLibraryContentTypeOnMatch(testCase)
            testCase.QueryClient.addQueryResponse(struct('x_id', testCase.ContentTypeIri));
            testCase.MockClient.setInstanceResponse(testCase.createContentTypeKgNode());
        end

        function node = createContentTypeKgNode(testCase)
            node = struct();
            node.x_id = testCase.ContentTypeIri;
            node.x_type = {'https://openminds.om-i.org/types/ContentType'};
            node.http___schema_org_identifier = ...
                {char(testCase.ContentTypeIri); char(testCase.ContentTypeOpenMindsIri)};
            node.(testCase.PropertyPrefix + "name") = 'text/markdown';
        end

        function payload = lastPayload(testCase, methodName)
            call = testCase.MockClient.getLastCallFor(methodName);
            testCase.assertNotEmpty(call, sprintf('Expected a call to %s', methodName))
            payload = jsondecode(call.args{2});
        end

        function verifyNothingWritten(testCase)
            for methodName = ["createNewInstanceWithId", "updateInstance", "replaceInstance"]
                testCase.verifyEqual(testCase.MockClient.getCallCount(methodName), 0, ...
                    sprintf('Expected no call to %s', methodName))
            end
        end

        function verifyEmbeddedContentType(testCase, payload, name)
            format = payload.(testCase.PropertyPrefix + "format");
            testCase.verifyFalse(isfield(format, 'x_id'), 'Expected an embedded object, not a link')
            testCase.verifyEqual(string(format.x_type), "https://openminds.om-i.org/types/ContentType")
            testCase.verifyEqual(string(format.(testCase.PropertyPrefix + "name")), name)
        end
    end
end
