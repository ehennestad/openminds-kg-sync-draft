classdef MoveTest < matlab.unittest.TestCase
% MoveTest - Unit tests for omkg.curation.move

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
        function testMoveSendsOneRequestPerIdentifier(testCase)
            omkg.curation.move([testCase.UUID1, testCase.UUID2], "collab-target", Client=testCase.Client);

            calls = testCase.Client.getCallsFor("moveInstance");
            testCase.verifyEqual(string(cellfun(@(args) args{1}, {calls.args})), ...
                [testCase.UUID1, testCase.UUID2]);
            testCase.verifyEqual(string(cellfun(@(args) args{2}, {calls.args})), ...
                ["collab-target", "collab-target"]);
        end

        function testMoveTakesInstancesAndKgIris(testCase)
            person = openminds.core.Person(id=testCase.kgIri(testCase.UUID1));
            omkg.curation.move(person, "collab-target", Client=testCase.Client);
            omkg.curation.move(testCase.kgIri(testCase.UUID2), "collab-target", Client=testCase.Client);
            omkg.curation.move({person}, "collab-target", Client=testCase.Client);

            calls = testCase.Client.getCallsFor("moveInstance");
            testCase.verifyEqual(string(cellfun(@(args) args{1}, {calls.args})), ...
                [testCase.UUID1, testCase.UUID2, testCase.UUID1]);
        end

        function testMoveKeepsTheLocalIdentifier(testCase)
            person = openminds.core.Person(id=testCase.kgIri(testCase.UUID1));

            omkg.curation.move(person, "collab-target", Client=testCase.Client);

            testCase.verifyEqual(string(person.id), testCase.kgIri(testCase.UUID1));
        end

        function testMovePassesTheServer(testCase)
            omkg.curation.move(testCase.UUID1, "collab-target", Server="prod", Client=testCase.Client);

            testCase.verifyTrue(testCase.Client.wasCalledWithOption( ...
                "moveInstance", "Server", ebrains.kg.enum.KGServer("prod")));
        end

        function testMoveRefusesAnInstanceWithoutKgIdentifier(testCase)
            % A new instance has a blank node identifier, "_:<uuid>".
            person = openminds.core.Person(givenName="Jane");

            testCase.verifyError(@() omkg.curation.move(person, "collab-target", Client=testCase.Client), ...
                "OMKG:validator:InvalidUUID");
            testCase.verifyEqual(testCase.Client.getCallCount("moveInstance"), 0);
        end

        function testMoveRefusesAnEmptySpace(testCase)
            testCase.verifyError(@() omkg.curation.move(testCase.UUID1, "", Client=testCase.Client), ...
                "MATLAB:validators:mustBeNonzeroLengthText");
            testCase.verifyEqual(testCase.Client.getCallCount("moveInstance"), 0);
        end

        function testMoveErrorStopsAtTheFailedInstance(testCase)
            % The KG answers 409 (Conflict) for a released instance.
            testCase.Client.setError("moveInstance", ...
                MException("EBRAINS:KG_API:moveInstance:Conflict", "Conflict"));

            testCase.verifyError( ...
                @() omkg.curation.move([testCase.UUID1, testCase.UUID2], "collab-target", Client=testCase.Client), ...
                "EBRAINS:KG_API:moveInstance:Conflict");
            testCase.verifyEqual(testCase.Client.getCallCount("moveInstance"), 1);
        end
    end

    methods (Static, Access = private)
        function iri = kgIri(uuid)
            iri = "https://kg.ebrains.eu/api/instances/" + uuid;
        end
    end
end
