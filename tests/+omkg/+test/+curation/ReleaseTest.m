classdef ReleaseTest < matlab.unittest.TestCase
% ReleaseTest - Unit tests for omkg.curation.release, omkg.curation.unrelease and omkg.curation.releaseStatus

    properties (Constant)
        UUID1 = "12345678-1234-5678-9012-123456789012"
        UUID2 = "87654321-4321-8765-2109-876543210987"
    end

    properties
        Client omkg.test.helper.mock.KGIntancesAPIMockClient
    end

    methods (TestClassSetup)
        function setupOnce(testCase)
            testCase.applyFixture(omkg.test.fixtures.KgOpenMindsVersionFixture());
        end
    end

    methods (TestMethodSetup)
        function createClient(testCase)
            testCase.Client = omkg.test.helper.mock.KGIntancesAPIMockClient();
        end
    end

    methods (Test)
        function testReleaseSendsOneRequestPerIdentifier(testCase)
            omkg.curation.release([testCase.UUID1, testCase.UUID2], Client=testCase.Client);

            calls = testCase.Client.getCallsFor("releaseInstance");
            testCase.verifyEqual(string(cellfun(@(args) args{1}, {calls.args})), ...
                [testCase.UUID1, testCase.UUID2]);
        end

        function testReleaseTakesInstancesAndKgIris(testCase)
            person = openminds.core.Person(id=testCase.kgIri(testCase.UUID1));
            omkg.curation.release(person, Client=testCase.Client);
            omkg.curation.release(testCase.kgIri(testCase.UUID2), Client=testCase.Client);
            omkg.curation.release({person}, Client=testCase.Client);

            calls = testCase.Client.getCallsFor("releaseInstance");
            testCase.verifyEqual(string(cellfun(@(args) args{1}, {calls.args})), ...
                [testCase.UUID1, testCase.UUID2, testCase.UUID1]);
        end

        function testReleasePassesTheServer(testCase)
            omkg.curation.release(testCase.UUID1, Server="prod", Client=testCase.Client);

            testCase.verifyTrue(testCase.Client.wasCalledWithOption( ...
                "releaseInstance", "Server", ebrains.kg.enum.KGServer("prod")));
        end

        function testReleaseRefusesAnInstanceWithoutKgIdentifier(testCase)
            % A new instance has a blank node identifier, "_:<uuid>".
            person = openminds.core.Person(givenName="Jane");

            testCase.verifyError(@() omkg.curation.release(person, Client=testCase.Client), ...
                "OMKG:validator:InvalidUUID");
            testCase.verifyEqual(testCase.Client.getCallCount("releaseInstance"), 0);
        end

        function testReleaseErrorStopsAtTheFailedInstance(testCase)
            testCase.Client.setError("releaseInstance", ...
                MException("EBRAINS:KG_API:releaseInstance:Forbidden", "Forbidden"));

            testCase.verifyError( ...
                @() omkg.curation.release([testCase.UUID1, testCase.UUID2], Client=testCase.Client), ...
                "EBRAINS:KG_API:releaseInstance:Forbidden");
            testCase.verifyEqual(testCase.Client.getCallCount("releaseInstance"), 1);
        end

        function testUnreleaseTakesInstancesAndIdentifiers(testCase)
            person = openminds.core.Person(id=testCase.kgIri(testCase.UUID1));

            omkg.curation.unrelease({person}, Server="prod", Client=testCase.Client);
            omkg.curation.unrelease(testCase.UUID2, Server="prod", Client=testCase.Client);

            calls = testCase.Client.getCallsFor("unreleaseInstance");
            testCase.verifyEqual(string(cellfun(@(args) args{1}, {calls.args})), ...
                [testCase.UUID1, testCase.UUID2]);
            testCase.verifyTrue(testCase.Client.wasCalledWithOption( ...
                "unreleaseInstance", "Server", ebrains.kg.enum.KGServer("prod")));
        end

        function testUnreleaseSkipsAnInstanceThatIsNotReleased(testCase)
            % The KG answers BadRequest to an unrelease of an unreleased instance
            testCase.Client.setErrorFor("unreleaseInstance", testCase.UUID1, ...
                MException("EBRAINS:KG_API:unreleaseInstance:BadRequest", "Instance not found"));
            testCase.Client.ReleaseStatusResponses = "UNRELEASED";

            omkg.curation.unrelease([testCase.UUID1, testCase.UUID2], Client=testCase.Client);

            calls = testCase.Client.getCallsFor("unreleaseInstance");
            testCase.verifyEqual(string(cellfun(@(args) args{1}, {calls.args})), ...
                [testCase.UUID1, testCase.UUID2]);
        end

        function testUnreleaseCarriesOnAndListsTheFailedInstances(testCase)
            testCase.Client.setErrorFor("unreleaseInstance", testCase.UUID1, ...
                MException("EBRAINS:KG_API:unreleaseInstance:Forbidden", "No release rights"));
            testCase.Client.ReleaseStatusResponses = "RELEASED";

            try
                omkg.curation.unrelease([testCase.UUID1, testCase.UUID2], Client=testCase.Client);
                testCase.verifyFail("unrelease did not error.")
            catch ME
                testCase.verifyEqual(ME.identifier, 'OMKG:curation:UnreleaseFailed')
                testCase.verifySubstring(ME.message, char(testCase.UUID1 + ": No release rights"))
                testCase.verifyFalse(contains(ME.message, testCase.UUID2))
                testCase.verifyEqual(ME.cause{1}.identifier, 'EBRAINS:KG_API:unreleaseInstance:Forbidden')
            end
            testCase.verifyEqual(testCase.Client.getCallCount("unreleaseInstance"), 2, ...
                "The instance after the failed one should still be unreleased");
        end

        function testUnreleaseOfAnUnknownInstanceFails(testCase)
            testCase.Client.setErrorFor("unreleaseInstance", testCase.UUID1, ...
                MException("EBRAINS:KG_API:unreleaseInstance:NotFound", "NotFound"));
            testCase.Client.setError("getReleaseStatus", ...
                MException("EBRAINS:KG_API:getReleaseStatus:NotFound", "NotFound"));

            testCase.verifyError( ...
                @() omkg.curation.unrelease(testCase.UUID1, Client=testCase.Client), ...
                "OMKG:curation:UnreleaseFailed");
        end

        function testStatusIsOneStringPerInstance(testCase)
            testCase.Client.ReleaseStatusResponses = ["RELEASED", "HAS_CHANGED"];

            status = omkg.curation.releaseStatus([testCase.UUID1; testCase.UUID2], Client=testCase.Client);

            testCase.verifyEqual(status, ["RELEASED"; "HAS_CHANGED"]);
            calls = testCase.Client.getCallsFor("getReleaseStatus");
            testCase.verifyEqual(string(cellfun(@(args) args{1}, {calls.args})), ...
                [testCase.UUID1, testCase.UUID2]);
        end

        function testStatusCoversOnlyTheInstanceItself(testCase)
            omkg.curation.releaseStatus(testCase.UUID1, Client=testCase.Client);

            testCase.verifyTrue(testCase.Client.wasCalledWithRequiredParam( ...
                "getReleaseStatus", "releaseTreeScope", ...
                ebrains.kg.enum.ReleaseTreeScope("TOP_INSTANCE_ONLY")));
        end

        function testStatusOfInstances(testCase)
            testCase.Client.ReleaseStatusResponses = "UNRELEASED";
            people = [openminds.core.Person(id=testCase.kgIri(testCase.UUID1)), ...
                openminds.core.Person(id=testCase.kgIri(testCase.UUID2))];

            status = omkg.curation.releaseStatus(people, Client=testCase.Client);

            testCase.verifyEqual(status, ["UNRELEASED", "UNRELEASED"]);
        end
    end

    methods (Static, Access = private)
        function iri = kgIri(uuid)
            iri = omkg.internal.constants.KgInstanceIRIPrefix + "/" + uuid;
        end
    end
end
